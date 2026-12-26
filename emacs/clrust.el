;;; clrust.el --- Rust on Common Lisp, driven from a Rust buffer over SLIME  -*- lexical-binding: t -*-

;;; Commentary:

;; clrust compiles Rust to Common Lisp: every `fn' becomes an ordinary
;; Lisp function in a running SBCL.  This file is the Emacs side.  It adds
;; a minor mode, `clrust-mode', to Rust buffers, and talks to the Lisp
;; through SLIME:
;;
;;   C-c C-c   compile the item around the cursor (fn, struct, impl...)
;;   C-c C-k   compile the whole buffer
;;   C-c C-r   call `main'
;;   C-c M-t   compile the buffer with its #[test] functions, and run them
;;   C-c C-e   evaluate Rust: the region, or an expression you type
;;   C-c RET   show the Lisp that the item around the cursor compiles to
;;   C-c M-d   disassemble the function around the cursor
;;   C-c C-t   trace or untrace it
;;   C-c C-y   start a call to it in the Lisp REPL
;;   C-c C-z   go to the Lisp REPL
;;
;; A Rust panic is a Lisp condition, so it stops in the SLIME debugger,
;; with restarts such as "supply a value and continue".
;;
;; `M-x clrust-slime' starts SBCL with the compiler loaded and connects.

;;; Code:

(require 'cl-lib)
(require 'slime)

(defgroup clrust nil
  "Rust, compiled to Common Lisp."
  :group 'languages)

(defconst clrust-home
  (file-name-directory
   (directory-file-name (file-name-directory (or load-file-name buffer-file-name))))
  "Where clrust lives: the directory that holds clrust.asd.")

(defcustom clrust-sbcl "sbcl"
  "The SBCL to run."
  :type 'string)

(defcustom clrust-swank-fasl-directory nil
  "Where SLIME's Lisp side keeps its compiled files, or nil for its default.
The default is a directory under ~/.slime."
  :type '(choice (const nil) directory))

(defcustom clrust-show-key-hints nil
  "Whether Rust buffers show the clrust keys in their header line."
  :type 'boolean)

(defvar-local clrust-package "RUST-USER"
  "The Lisp package this buffer's Rust is compiled into.")
(put 'clrust-package 'safe-local-variable #'stringp)

(defvar clrust-eval-history nil)

;;; ------------------------------------------------------------------
;;; Starting the Lisp

(defun clrust--lisp-string (form)
  "FORM, printed so that a Lisp reader gets it back."
  (let ((print-escape-newlines nil) (print-length nil) (print-level nil))
    (prin1-to-string form)))

(defun clrust--load-forms ()
  "The Lisp forms that load the compiler, as strings."
  (list "(require :asdf)"
        (clrust--lisp-string
         `(asdf:load-asd ,(expand-file-name "clrust.asd" clrust-home)))
        "(asdf:load-system :clrust)"))

(defun clrust--swank-forms ()
  "The Lisp forms that load SLIME's Lisp side, as a list."
  (let ((loader (expand-file-name (if (file-name-absolute-p slime-backend)
                                      slime-backend
                                    (concat slime-path slime-backend)))))
    `((load ,(slime-to-lisp-filename loader) :verbose t)
      ,@(when clrust-swank-fasl-directory
          `((setf (symbol-value (read-from-string "swank-loader::*fasl-directory*"))
                  ,(slime-to-lisp-filename
                    (file-name-as-directory
                     (expand-file-name clrust-swank-fasl-directory))))))
      (funcall (read-from-string "swank-loader:init") :from-emacs t))))

(defun clrust--slime-init (port-filename _coding-system)
  "What SLIME sends a new Lisp to make it listen: see `slime-init-command'."
  (format "%s\n\n"
          (clrust--lisp-string
           `(progn
              ,@(clrust--swank-forms)
              (funcall (read-from-string "swank:start-server")
                       ,(slime-to-lisp-filename port-filename))))))

;;;###autoload
(defun clrust-slime ()
  "Start SBCL with clrust loaded, and connect SLIME to it."
  (interactive)
  (slime-start :program clrust-sbcl
               :program-args (cons "--noinform"
                                   (cl-mapcan (lambda (form) (list "--eval" form))
                                              (clrust--load-forms)))
               :name 'clrust
               :init #'clrust--slime-init))

(defun clrust-warm-up ()
  "Compile everything a first `clrust-slime' would have to: the compiler
and SLIME's Lisp side.  For the first run of bin/clrust-emacs."
  (let ((args (append (list "--noinform" "--non-interactive")
                      (cl-mapcan (lambda (form) (list "--eval" form))
                                 (append (clrust--load-forms)
                                         (mapcar #'clrust--lisp-string
                                                 (clrust--swank-forms)))))))
    (with-temp-buffer
      (let ((status (apply #'call-process clrust-sbcl nil t nil args)))
        (unless (eql status 0)
          (princ (buffer-string))
          (error "SBCL could not load clrust and SLIME (exit status %s)" status))))))

(defconst clrust--banner
  (concat "; clrust: the Rust you compile lands here, as Lisp functions.\n"
          ";   (add 1 2)   (disassemble 'add)   (trace fib)"
          "   (rust:repl) gives a rust> prompt\n"))

(defun clrust--connected ()
  "Set a new Lisp up for Rust: the REPL starts out in the Rust package."
  (when (and (fboundp 'slime-repl-set-package)
             (ignore-errors (slime-eval '(cl:and (cl:find-package "CLRUST") cl:t))))
    (ignore-errors
      (slime-repl-set-package "RUST-USER")
      (with-current-buffer (slime-output-buffer)
        (slime-repl-clear-buffer)
        (slime-write-string clrust--banner)))))

(add-hook 'slime-connected-hook #'clrust--connected 90)

;;; ------------------------------------------------------------------
;;; Talking to the Lisp

(defun clrust--source ()
  (save-restriction
    (widen)
    (buffer-substring-no-properties (point-min) (point-max))))

(defun clrust--offset (&optional position)
  "POSITION (default: the cursor) as an offset into `clrust--source'."
  (1- (or position (point))))

(defun clrust--name ()
  (if buffer-file-name (file-name-nondirectory buffer-file-name) (buffer-name)))

(defun clrust--file ()
  "The file of this buffer, for the Lisp to look beside: `mod name;' is there."
  (and buffer-file-name (expand-file-name buffer-file-name)))

(defun clrust--show-error (buffer message line column)
  "Show the compile error MESSAGE, and put BUFFER's cursor on LINE, COLUMN."
  (when (and line (buffer-live-p buffer))
    (with-current-buffer buffer
      (let ((position (save-excursion
                        (save-restriction
                          (widen)
                          (goto-char (point-min))
                          (forward-line (1- line))
                          (min (line-end-position)
                               (+ (point) (max 0 (1- (or column 1)))))))))
        (push-mark nil t)
        (goto-char position)
        (dolist (window (get-buffer-window-list buffer nil t))
          (set-window-point window position))
        (slime-flash-region position (min (point-max) (1+ position))))))
  (message "%s" message))

(defun clrust--call (form on-ok)
  "Evaluate FORM in the Lisp, asynchronously.
The answer is (:ok . ARGS), in which case ON-OK is applied to ARGS, or a
compile error, which is shown with the cursor on it."
  (unless (slime-connected-p)
    (user-error "No Lisp yet: M-x clrust-slime starts one with clrust loaded"))
  (let ((buffer (current-buffer)))
    (slime-eval-async form
      (lambda (answer)
        (pcase answer
          (`(:ok . ,args) (apply on-ok args))
          (`(:error ,message ,line ,column)
           (clrust--show-error buffer message line column))
          (_ (message "clrust: unexpected answer %S" answer))))
      "CLRUST")))

(defun clrust--flash (start end)
  "Flash the text between the source offsets START and END."
  (when (and start end)
    (save-restriction
      (widen)
      (slime-flash-region (1+ start) (min (point-max) (1+ end))))))

(defun clrust--show (text)
  (message "%s" (if (string= text "") "done" text)))

(defun clrust--popup (name text mode)
  "Show TEXT in the buffer NAME, in major mode MODE, without selecting it."
  (let ((buffer (get-buffer-create name)))
    (with-current-buffer buffer
      (let ((inhibit-read-only t))
        (erase-buffer)
        (insert text)
        (funcall mode)
        (goto-char (point-min))
        (setq buffer-read-only t)
        (set-buffer-modified-p nil)))
    (display-buffer buffer)))

(define-derived-mode clrust-lisp-view-mode lisp-mode "Rust->Lisp"
  "For reading the Lisp that Rust compiled to.  \\`q' puts it away."
  (setq-local slime-buffer-package "CLRUST"))
(define-key clrust-lisp-view-mode-map (kbd "q") #'quit-window)

(define-derived-mode clrust-rust-view-mode rust-mode "Macro->Rust"
  "For reading the Rust that a macro wrote.  \\`q' puts it away.")
(define-key clrust-rust-view-mode-map (kbd "q") #'quit-window)

(define-derived-mode clrust-text-view-mode special-mode "clrust"
  "For reading what the Lisp had to say.")

;;; ------------------------------------------------------------------
;;; Commands

(defun clrust-compile-defun ()
  "Compile the top-level item around the cursor: a fn, struct, enum, impl...
It takes effect at once, in the running Lisp: callers of a function pick
up its new definition.  A loose statement or expression is run instead."
  (interactive)
  (clrust--call `(clrust::emacs-eval-at ,(clrust--source) ,(clrust--offset)
                                        :name ,(clrust--name) :file ,(clrust--file)
                                        :package ,clrust-package)
                (lambda (text &optional start end)
                  (clrust--flash start end)
                  (clrust--show text))))

(defun clrust-compile-buffer ()
  "Compile everything in this buffer."
  (interactive)
  (clrust--call `(clrust::emacs-load ,(clrust--source)
                                     :name ,(clrust--name) :file ,(clrust--file)
                                     :package ,clrust-package)
                (lambda (text &optional has-main)
                  (message "%s%s" text
                           (if has-main
                               (substitute-command-keys
                                "  (\\[clrust-run-main] calls main)")
                             "")))))

(defun clrust-run-main ()
  "Call the Rust `main'.  What it prints goes to the Lisp REPL."
  (interactive)
  (clrust--call `(clrust::emacs-run-main :package ,clrust-package) #'clrust--show))

(defun clrust-test-buffer ()
  "Compile this buffer as it is built for testing, and run its tests.
The functions marked #[test] are compiled only for this, and so is what
stands under #[cfg(test)].  What came of each is shown as `cargo test'
shows it; `main' is not called."
  (interactive)
  (clrust--call `(clrust::emacs-test ,(clrust--source)
                                     :name ,(clrust--name) :file ,(clrust--file)
                                     :package ,clrust-package)
                (lambda (summary report)
                  (clrust--popup "*clrust tests*" report #'clrust-text-view-mode)
                  (message "%s" summary))))

(defun clrust-eval (rust &optional line)
  "Evaluate the string RUST: statements, with an expression last if you like.
With an active region, evaluate that; otherwise ask."
  (interactive
   (if (use-region-p)
       (list (buffer-substring-no-properties (region-beginning) (region-end))
             (line-number-at-pos (region-beginning) t))
     (list (read-string "Rust: " nil 'clrust-eval-history))))
  (clrust--call `(clrust::emacs-eval ,rust :package ,clrust-package
                                     ,@(when line `(:name ,(clrust--name) :line ,line)))
                #'clrust--show))

(defun clrust-expand ()
  "Show the Lisp that the item around the cursor compiles to.
With an active region, show what that compiles to."
  (interactive)
  (let ((show (lambda (text &rest _)
                (clrust--popup "*clrust lisp*" text #'clrust-lisp-view-mode))))
    (if (use-region-p)
        (clrust--call `(clrust::emacs-expand
                        ,(buffer-substring-no-properties (region-beginning) (region-end))
                        :package ,clrust-package)
                      show)
      (clrust--call `(clrust::emacs-expand-at ,(clrust--source) ,(clrust--offset)
                                              :package ,clrust-package)
                    show))))

(defun clrust-macroexpand (&optional all)
  "Show what the macro call around the cursor writes, as Rust.
That is one step.  With a prefix argument, go on for as long as what was
written is one macro call itself.  Nothing has to be compiled first: the
buffer is read, and the macros that are known where the call stands are the
ones that count."
  (interactive "P")
  (clrust--call `(clrust::emacs-macroexpand-at ,(clrust--source) ,(clrust--offset)
                                               :package ,clrust-package
                                               :name ,(clrust--name) :file ,(clrust--file)
                                               :all ,(and all t))
                (lambda (text &optional start end)
                  (cond (start
                         (clrust--flash start end)
                         (clrust--popup "*clrust macroexpansion*" text #'clrust-rust-view-mode))
                        (t (message "%s" text))))))

(defun clrust--with-function (action)
  "Call ACTION with the Rust name of the function around the cursor, the
names of the Lisp functions it is, and a note.  There is one Lisp function
for most; something generic is one for each set of types it has been used
with.  There is none if it has not been compiled yet, and then the note, if
there is one, says what else is the matter."
  (clrust--call `(clrust::emacs-function-at ,(clrust--source) ,(clrust--offset)
                                            :package ,clrust-package)
                (lambda (rust-name &optional lisp-names note)
                  (if rust-name
                      (funcall action rust-name lisp-names note)
                    (message "The cursor is not in a function")))))

(defun clrust-disassemble ()
  "Disassemble the function around the cursor.  It is machine code already."
  (interactive)
  (let ((package clrust-package))
    (clrust--with-function
     (lambda (rust-name &rest _)
       (clrust--call `(clrust::emacs-disassemble ,rust-name :package ,package)
                     (lambda (text)
                       (clrust--popup "*clrust disassembly*" text
                                      #'clrust-text-view-mode)))))))

(defun clrust-toggle-trace ()
  "Trace the function around the cursor, or stop tracing it."
  (interactive)
  (let ((package clrust-package))
    (clrust--with-function
     (lambda (rust-name &rest _)
       (clrust--call `(clrust::emacs-toggle-trace ,rust-name :package ,package)
                     #'clrust--show)))))

(defun clrust-call-defun ()
  "Go to the Lisp REPL and start a call to the function around the cursor.
Something generic is a Lisp function for each set of types it has been used
with: if there are several, this asks which."
  (interactive)
  (clrust--with-function
   (lambda (rust-name lisp-names note)
     (if (null lisp-names)
         (message "%s" (or note (format-message "`%s' is not compiled yet" rust-name)))
       (let ((lisp-name (if (cdr lisp-names)
                            (completing-read (format-message "Which `%s'? " rust-name)
                                             lisp-names nil t)
                          (car lisp-names))))
         (slime-switch-to-output-buffer)
         (goto-char (point-max))
         (insert "(" lisp-name " "))))))

(defun clrust-switch-to-repl ()
  "Go to the Lisp REPL, where every Rust function is a Lisp function."
  (interactive)
  (unless (slime-connected-p)
    (user-error "No Lisp yet: M-x clrust-slime starts one with clrust loaded"))
  (slime-switch-to-output-buffer))

(defun clrust-repl ()
  "Start a rust> prompt inside the Lisp REPL.  :quit gets you back to Lisp."
  (interactive)
  (clrust-switch-to-repl)
  (goto-char (point-max))
  (insert "(rust:repl)")
  (slime-repl-return))

;;; ------------------------------------------------------------------
;;; The mode

(defvar clrust-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "C-c C-c") #'clrust-compile-defun)
    (define-key map (kbd "C-M-x") #'clrust-compile-defun)
    (define-key map (kbd "C-x C-e") #'clrust-compile-defun)
    (define-key map (kbd "C-c C-k") #'clrust-compile-buffer)
    (define-key map (kbd "C-c C-l") #'clrust-compile-buffer)
    (define-key map (kbd "C-c C-r") #'clrust-run-main)
    (define-key map (kbd "C-c M-t") #'clrust-test-buffer)
    (define-key map (kbd "C-c C-e") #'clrust-eval)
    (define-key map (kbd "C-c C-m") #'clrust-expand)
    (define-key map (kbd "C-c M-m") #'clrust-macroexpand)
    (define-key map (kbd "C-c M-d") #'clrust-disassemble)
    (define-key map (kbd "C-c C-t") #'clrust-toggle-trace)
    (define-key map (kbd "C-c C-y") #'clrust-call-defun)
    (define-key map (kbd "C-c C-z") #'clrust-switch-to-repl)
    map))

(defconst clrust--key-hints
  " C-c C-c compile | C-c C-k file | C-c C-r run | C-c RET Lisp | C-c C-z REPL")

;;;###autoload
(define-minor-mode clrust-mode
  "Compile the Rust in this buffer into a running Lisp, a piece at a time.

\\{clrust-mode-map}"
  :lighter " clrust"
  :keymap clrust-mode-map
  (when clrust-show-key-hints
    (setq header-line-format (and clrust-mode clrust--key-hints))))

(provide 'clrust)

;;; clrust.el ends here
