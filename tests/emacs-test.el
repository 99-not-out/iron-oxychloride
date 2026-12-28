;;; emacs-test.el --- drive clrust.el through a real SLIME session  -*- lexical-binding: t -*-

;; Run by tests/emacs.sh:
;;
;;     emacs --batch --init-directory=emacs -l emacs/init.el -l tests/emacs-test.el
;;
;; Starts SBCL the way bin/clrust-emacs does, then calls the editor commands
;; on examples/demo.rs and checks what they report.

(require 'cl-lib)

(defvar clrust-test-messages nil "Everything `message' has said, newest first.")
(defvar clrust-test-failures 0)

(advice-add 'message :before
            (lambda (format-string &rest args)
              (when format-string
                (push (apply #'format-message format-string args) clrust-test-messages))))

(defun clrust-test-wait (what predicate &optional seconds)
  "Wait until PREDICATE returns true; fail the run after SECONDS (default 60)."
  (let ((deadline (+ (float-time) (or seconds 60))) value)
    (while (and (not (setq value (funcall predicate))) (< (float-time) deadline))
      (accept-process-output nil 0.05))
    (unless value
      (princ (format "TIMED OUT waiting for %s\n" what))
      (kill-emacs 1))
    value))

(defun clrust-test-said (regexp)
  "The latest message matching REGEXP, if any."
  (cl-find-if (lambda (m) (string-match-p regexp m)) clrust-test-messages))

(defmacro clrust-test-command (description regexp &rest body)
  "Run BODY, an editor command, and check that it reports something matching REGEXP."
  (declare (indent 2))
  `(progn
     (setq clrust-test-messages nil)
     ,@body
     (clrust-test-wait ,description (lambda () (clrust-test-said ,regexp)))
     (princ (format "ok   %s\n" ,description))))

(defun clrust-test-check (description value)
  (princ (format "%s %s\n" (if value "ok  " "FAIL") description))
  (unless value (cl-incf clrust-test-failures)))

(defun clrust-test-goto (text)
  (goto-char (point-min))
  (search-forward text))

;;; ------------------------------------------------------------------

(clrust-demo-configure)
(clrust-slime)
(clrust-test-wait "the Lisp to start and SLIME to connect" #'slime-connected-p 180)
;; (SLIME is connected a moment before it has run what is hooked onto the
;; connection, and one of those hooks is what puts the REPL in the Rust
;; package. To go on before they are done is to have the REPL appear, and
;; take the cursor, in the middle of a later check.)
(clrust-test-wait "the REPL to be put in the Rust package"
                  (lambda () (equal (slime-lisp-package) "RUST-USER")))
(princ "ok   connected, and the REPL is in the Rust package\n")

(find-file (expand-file-name "examples/demo.rs" clrust-home))
(clrust-test-check "a .rs file gets rust-mode and clrust-mode"
                   (and (derived-mode-p 'rust-mode) clrust-mode))

(clrust-test-command "C-c C-k compiles the buffer" "demo.rs: [0-9]+ definitions compiled into RUST-USER"
  (clrust-compile-buffer))
(clrust-test-check "Lisp can call the Rust: (add 4294967295 2) => 1"
                   (equal (slime-eval '(rust-user::add 4294967295 2)) 1))
(clrust-test-check "a struct from Lisp: (point.manhattan (make-point ...) ...) => 7"
                   (equal (slime-eval '(rust-user::point.manhattan
                                        (rust-user::make-point :x 1 :y 2)
                                        (rust-user::make-point :x 4 :y 6)))
                          7))

(clrust-test-goto "fib(n - 1)")
(clrust-test-command "C-c C-c compiles the item at the cursor" "fn fib(n: u64) -> u64  =>  #'RUST-USER::FIB"
  (clrust-compile-defun))

(clrust-test-command "C-c C-e evaluates Rust" "^55 : u64"
  (clrust-eval "fib(10)"))

(clrust-expand)
(clrust-test-wait "C-c RET to show the Lisp"
                  (lambda ()
                    (let ((buffer (get-buffer "*clrust lisp*")))
                      (and buffer
                           (with-current-buffer buffer
                             (string-match-p "(defun fib (n)" (buffer-string)))))))
(princ "ok   C-c RET shows the generated Lisp\n")

(clrust-test-command "C-c C-t traces" "fib is traced"
  (clrust-toggle-trace))
(clrust-test-command "C-c C-t again untraces" "fib is no longer traced"
  (clrust-toggle-trace))

(clrust-disassemble)
(clrust-test-wait "C-c M-d to disassemble"
                  (lambda ()
                    (let ((buffer (get-buffer "*clrust disassembly*")))
                      (and buffer
                           (with-current-buffer buffer
                             (string-match-p "disassembly for RUST-USER::FIB" (buffer-string)))))))
(princ "ok   C-c M-d shows machine code\n")

(clrust-test-goto "self.x - other.x")
(clrust-call-defun)
(clrust-test-wait "C-c C-y to start a call in the REPL"
                  (lambda ()
                    (with-current-buffer (slime-output-buffer)
                      (string-match-p "(point\\.manhattan \\'" (buffer-string)))))
(princ "ok   C-c C-y starts (point.manhattan in the REPL\n")
(with-current-buffer (slime-output-buffer) (slime-repl-kill-input))

(with-current-buffer (get-file-buffer (expand-file-name "examples/demo.rs" clrust-home))
  (clrust-test-command "C-c C-r runs main" "main returned"
    (clrust-run-main))
  (clrust-test-wait "main's output in the REPL"
                    (lambda ()
                      (with-current-buffer (slime-output-buffer)
                        (string-match-p "fib(30) = 832040" (buffer-string)))))
  (princ "ok   main's output arrives in the REPL\n"))

;; traits: an impl for a struct is a method of the trait's generic function
(find-file (expand-file-name "examples/solids.rs" clrust-home))
(clrust-test-command "C-c C-k compiles a file with traits"
    "solids.rs: [0-9]+ definitions compiled into RUST-USER"
  (clrust-compile-buffer))
(clrust-test-check "a trait method is a generic function: (solid.volume (make-brick ...)) => 6.0"
                   (and (slime-eval '(cl:typep (cl:function rust-user::solid.volume) 'cl:generic-function))
                        (equal (slime-eval '(rust-user::solid.volume
                                             (rust-user::make-brick :width 2d0 :depth 3d0 :height 1d0)))
                               6.0)))

(clrust-test-goto "self.width * self.depth")
(clrust-test-command "C-c C-c in an impl compiles its methods"
    "fn <Brick as Solid>::volume(&self) -> f64  =>  a method of #'RUST-USER::SOLID.VOLUME"
  (clrust-compile-defun))

(clrust-expand)
(clrust-test-wait "C-c RET to show the methods"
                  (lambda ()
                    (let ((buffer (get-buffer "*clrust lisp*")))
                      (and buffer
                           (with-current-buffer buffer
                             (string-match-p "(defmethod solid.volume ((self brick))" (buffer-string)))))))
(princ "ok   C-c RET shows an impl as methods\n")

(clrust-test-command "C-c C-t in an impl traces the generic function" "solid.volume is traced"
  (clrust-toggle-trace))
(clrust-test-command "and untraces it" "solid.volume is no longer traced"
  (clrust-toggle-trace))

(clrust-disassemble)
(clrust-test-wait "C-c M-d to disassemble a method"
                  (lambda ()
                    (let ((buffer (get-buffer "*clrust disassembly*")))
                      (and buffer
                           (with-current-buffer buffer
                             (string-match-p "FAST-METHOD RUST-USER::SOLID\\.VOLUME[ \n]+(RUST-USER::BRICK)"
                                             (buffer-string)))))))
(princ "ok   C-c M-d shows the machine code of that impl's method\n")

(clrust-test-goto "self.pence / 100")
(clrust-call-defun)
(clrust-test-wait "C-c C-y in the impl of a standard trait"
                  (lambda ()
                    (with-current-buffer (slime-output-buffer)
                      (string-match-p "(money\\.display\\.fmt \\'" (buffer-string)))))
(princ "ok   C-c C-y names the function of an `impl fmt::Display`\n")
(with-current-buffer (slime-output-buffer) (slime-repl-kill-input))

;; generics: a Lisp function for each set of types, and the keys work on all of them
(find-file (expand-file-name "examples/ring.rs" clrust-home))
(clrust-test-command "C-c C-k compiles a file with generics"
    "ring.rs: [0-9]+ definitions compiled into RUST-USER"
  (clrust-compile-buffer))
(clrust-test-check "a generic function is a Lisp function for each type: (tally<i32> #(3 1 3) 3) => 2"
                   (equal (slime-eval '(rust-user::tally<i32> (cl:vector 3 1 3) 3)) 2))
(clrust-test-check "a generic struct is a Lisp struct for each: (ring<f64>.to-vec ...) => #(2.0 3.0)"
                   (equal (slime-eval '(cl:let ((ring (rust-user::ring<f64>.new 2)))
                                         (cl:dolist (x '(1d0 2d0 3d0))
                                           (rust-user::ring<f64>.push ring x))
                                         (cl:coerce (rust-user::ring<f64>.to-vec ring) 'cl:list)))
                          '(2.0 3.0)))

(clrust-test-goto "count += 1")
(clrust-test-command "C-c C-c on a generic function makes each of its functions again"
    "fn tally::<i32>(items: &\\[i32\\], wanted: &i32) -> usize  =>  #'\\(RUST-USER::\\)?TALLY<I32>"
  (clrust-compile-defun))

(clrust-expand)
(clrust-test-wait "C-c RET on a generic function"
                  (lambda ()
                    (let ((buffer (get-buffer "*clrust lisp*")))
                      (and buffer
                           (with-current-buffer buffer
                             (and (string-match-p "(defun tally<i32> (items wanted)" (buffer-string))
                                  (string-match-p "(defun tally<string> (items wanted)"
                                                  (buffer-string))))))))
(princ "ok   C-c RET shows every function made from a generic one\n")

(clrust-test-command "C-c C-t traces them all" "tally<string>, tally<i32> are traced"
  (clrust-toggle-trace))
(clrust-test-command "and untraces them" "tally<string>, tally<i32> are no longer traced"
  (clrust-toggle-trace))

(clrust-disassemble)
(clrust-test-wait "C-c M-d on a generic function"
                  (lambda ()
                    (let ((buffer (get-buffer "*clrust disassembly*")))
                      (and buffer
                           (with-current-buffer buffer
                             (and (string-match-p "disassembly for RUST-USER::TALLY<I32>" (buffer-string))
                                  (string-match-p "disassembly for RUST-USER::TALLY<STRING>"
                                                  (buffer-string))))))))
(princ "ok   C-c M-d shows the machine code of each\n")

;; in `impl<T: Clone + Into<f64>> Average for Ring<T>`
(clrust-test-goto "total / items.len()")
(clrust-expand)
(clrust-test-wait "C-c RET in a generic impl"
                  (lambda ()
                    (let ((buffer (get-buffer "*clrust lisp*")))
                      (and buffer
                           (with-current-buffer buffer
                             (and (string-match-p "(defmethod average.average ((self ring<f64>))"
                                                  (buffer-string))
                                  (string-match-p "(defmethod average.average ((self ring<u8>))"
                                                  (buffer-string))))))))
(princ "ok   C-c RET in an `impl<T>` shows the methods for each type it is used for\n")
(clrust-test-command "C-c C-t in an `impl<T>` traces the trait's generic function"
    "average.average is traced"
  (clrust-toggle-trace))
(clrust-test-command "and untraces it" "average.average is no longer traced"
  (clrust-toggle-trace))

;; in `impl<T: Clone> Ring<T>`: four rings are in use, so C-c C-y has to ask
(clrust-test-goto "self.slots[self.oldest] = item")
(let (asked)
  (cl-letf (((symbol-function 'completing-read)
             (lambda (prompt collection &rest _)
               (setq asked (cons prompt collection))
               (car (last collection)))))
    (clrust-call-defun)
    (clrust-test-wait "C-c C-y in a generic method"
                      (lambda ()
                        (with-current-buffer (slime-output-buffer)
                          (string-match-p "(ring<[a-z0-9]+>\\.push \\'" (buffer-string))))))
  (clrust-test-check "C-c C-y asks which of a generic method's functions to call"
                     (and asked
                          (string-match-p "Ring::push" (car asked))
                          (equal (sort (copy-sequence (cdr asked)) #'string<)
                                 '("ring<f64>.push" "ring<string>.push"
                                   "ring<u8>.push" "ring<usize>.push")))))
(with-current-buffer (slime-output-buffer) (slime-repl-kill-input))

;; threads: a Rust thread is a Lisp thread, and SLIME lists it
(find-file (expand-file-name "examples/crew.rs" clrust-home))
(clrust-test-command "C-c C-k compiles a file with threads"
    "crew.rs: [0-9]+ definitions compiled into RUST-USER"
  (clrust-compile-buffer))
(clrust-test-command "C-c C-r runs its main" "main returned"
  (clrust-run-main))
(clrust-test-wait "what the threads printed, in the REPL"
                  (lambda ()
                    (with-current-buffer (slime-output-buffer)
                      (let ((text (buffer-string)))
                        (and (string-match-p "7 lifts by 3 cranes, 7 in all" text)
                             (string-match-p "the watch heard 2 reports" text)
                             (string-match-p "and this is Some(\"main\")" text))))))
(princ "ok   what the threads print arrives in the REPL\n")
(clrust-test-check "and so does the panic of one of them, which is no business of the debugger's"
                   (and (with-current-buffer (slime-output-buffer)
                          (string-match-p "the sling gave way" (buffer-string)))
                        (not (cl-find-if (lambda (b) (string-prefix-p "*sldb" (buffer-name b)))
                                         (buffer-list)))))
(slime-eval '(cl:progn (cl:defparameter rust-user::*watch* (rust-user::watch.keep "night watch"))
                       t))
(clrust-test-check "a Rust thread is in SLIME's list of threads, under its name"
                   (cl-find "night watch" (cdr (slime-eval '(swank:list-threads)))
                            :key #'cadr :test #'equal))
(slime-eval '(swank:quit-thread-browser))
(clrust-test-check "Lisp tells it something and stands it down: (watch.stand-down *watch*) => 1"
                   (progn (slime-eval '(rust-user::watch.report rust-user::*watch*
                                                                "a light to the north"))
                          (equal (slime-eval '(rust-user::watch.stand-down rust-user::*watch*)) 1)))
(clrust-test-check "Rust runs in a thread that Lisp made: (unload (vector \"tea\" \"tin\") 2)"
                   (equal (slime-eval '(cl:coerce
                                        (cl:aref (sb-thread:join-thread
                                                  (sb-thread:make-thread
                                                   (cl:lambda ()
                                                     (rust-user::unload (cl:vector "tea" "tin") 2))))
                                                 0)
                                        'cl:list))
                          '("tea" "tin")))

;; the tests of a buffer: compiled with it, run, and reported as `cargo test` reports them
(with-current-buffer (find-file-noselect (expand-file-name "tests/unit/tides.rs" clrust-home))
  (setq-local clrust-package "TIDE-TABLE")
  (clrust-test-command "C-c M-t runs the tests in the buffer" "tides.rs: 8 passed; 8 failed; 3 ignored"
    (clrust-test-buffer))
  (let ((report (with-current-buffer "*clrust tests*" (buffer-string))))
    (clrust-test-check "and shows what each of them came to, in the words of Rust's test runner"
                       (and (string-match-p "^test tests::and_says_why - should panic \\.\\.\\. ok$" report)
                            (string-match-p "^test tests::slack_water_is_the_first_hour \\.\\.\\. FAILED$"
                                            report)
                            (string-match-p "^  left: Some(3)$" report)
                            (string-match-p "^test result: FAILED\\. 8 passed; 8 failed; 3 ignored" report)
                            t)))
  (clrust-test-check "a test is a Lisp function like any other, in the package of its module"
                     (equal (slime-eval '(cl:list (cl:and (cl:fboundp 'tide-table.tests::in-fathoms) cl:t)
                                                  (tide-table::range 5.5d0 1.25d0)))
                            '(t 4.25)))
  ;; the commands that ask for a function know the one in a module of a module
  (clrust-test-goto "let knots = 7")
  (clrust-test-command "C-c C-t traces the function around the cursor, in a module of a module"
      "a-message-of-its-own is traced"
    (clrust-toggle-trace))
  (clrust-test-check "which is the function of that module"
                     (equal (slime-eval '(cl:mapcar 'cl:prin1-to-string (cl:eval '(cl:trace))) "CL-USER")
                            '("TIDE-TABLE.TESTS.AT-NIGHT::A-MESSAGE-OF-ITS-OWN")))
  (clrust-test-command "and untraces it" "a-message-of-its-own is no longer traced"
    (clrust-toggle-trace))
  ;; a piece that is compiled by itself is compiled with its tests
  (clrust-test-goto "assert_ne!(range(3.0, 1.0), 0.0)")
  (clrust-test-command "C-c C-c on a #[test] compiles it, as it does any function"
      "fn outside_any_module()  =>  #'TIDE-TABLE::OUTSIDE-ANY-MODULE"
    (clrust-compile-defun)))

;; a program in several files: the modules of a buffer are found beside its file
(with-current-buffer (find-file-noselect (expand-file-name "tests/files/harbour.rs" clrust-home))
  (setq-local clrust-package "HARBOUR")
  (clrust-test-command "C-c C-k compiles a buffer whose modules are in files of their own"
      "harbour.rs: [0-9]+ definitions compiled into HARBOUR"
    (clrust-compile-buffer))
  (clrust-test-check "each of them a package, as a module that is written out is"
                     (equal (slime-eval '(cl:list (cl:funcall (cl:find-symbol "LENGTH" "HARBOUR.QUAY"))
                                                  (cl:funcall (cl:find-symbol "COUNT"
                                                                              "HARBOUR.QUAY.BERTH.BOLLARD"))))
                            '(120 6)))
  (clrust-test-goto "mod quay;")
  (clrust-test-command "C-c C-c on `mod quay;` compiles the file of that module"
      "fn quay::length() -> u32  =>  #'HARBOUR.QUAY:LENGTH"
    (clrust-compile-defun))
  (clrust-test-command "C-c M-t compiles it with the modules that are only for its tests"
      "harbour.rs: 2 passed; 0 failed; 0 ignored"
    (clrust-test-buffer)))

;; what a macro writes for the call at the cursor: of a buffer that nobody
;; has compiled, and of a macro that only its module knows
(with-temp-buffer
  (insert "macro_rules! ply { ($n:expr) => { $n * 2 }; }\n"
          "mod loft {\n"
          "    macro_rules! strand { ($n:expr) => { ply!($n + 1) }; }\n"
          "    pub fn rope() -> i32 { strand!(3) }\n"
          "    pub fn frayed() -> i32 { strand!() }\n"
          "}\n")
  (rust-mode)
  (clrust-mode 1)
  (cl-flet ((shown (text)
              (lambda ()
                (let ((buffer (get-buffer "*clrust macroexpansion*")))
                  (and buffer
                       (with-current-buffer buffer
                         (and (derived-mode-p 'rust-mode)
                              (string= (string-trim (buffer-string)) text))))))))
    (clrust-test-goto "strand!(3")
    (clrust-macroexpand)
    (clrust-test-wait "C-c M-m to show what the macro wrote" (shown "ply!(3 + 1)"))
    (princ "ok   C-c M-m shows what the macro call at the cursor writes, as Rust\n")
    (clrust-macroexpand t)
    (clrust-test-wait "C-u C-c M-m to go all the way" (shown "(3 + 1) * 2"))
    (princ "ok   C-u C-c M-m goes on while that is a macro call itself\n"))
  (clrust-test-goto "strand!(")
  (search-forward "strand!(")
  (clrust-test-command "a call that no rule matches is reported"
      "error: unexpected end of macro invocation"
    (clrust-macroexpand))
  (clrust-test-check "and the cursor is on the call" (looking-at-p "strand!() }")))

;; a compile error: reported, and the cursor put on it
(with-temp-buffer
  (insert "fn fine() -> i32 { 1 }\n\nfn broken(a: i32) -> i32 {\n    a + nothing\n}\n")
  (rust-mode)
  (clrust-mode 1)
  (goto-char (point-max))
  (clrust-test-command "a compile error is reported, with rustc's code for it"
      "error\\[E0425\\]: cannot find value `nothing` in this scope"
    (clrust-compile-defun))
  (clrust-test-check "and the cursor is on it"
                     (looking-at-p "nothing")))

;; a panic lands in the SLIME debugger, restarts and all
(slime-eval-async '(rust-user::total-ports "8080" "http"))
(let ((debugger (clrust-test-wait "the debugger"
                                  (lambda ()
                                    (cl-find-if (lambda (b) (string-prefix-p "*sldb" (buffer-name b)))
                                                (buffer-list))))))
  (with-current-buffer debugger
    (clrust-test-wait "the debugger to fill in" (lambda () (> (buffer-size) 0)))
    (let ((text (buffer-string)))
      (clrust-test-check "a panic opens the SLIME debugger with Rust's message"
                         (string-match-p "called `Result::unwrap()` on an `Err` value: ParseIntError { kind: InvalidDigit }"
                                         text))
      (clrust-test-check "which offers to supply a value and carry on"
                         (string-match-p "\\[USE-VALUE\\] Supply a value" text))
      (clrust-test-check "and shows the Rust functions on the stack"
                         (and (string-match-p "(PARSE-PORT \"http\")" text)
                              (string-match-p "(TOTAL-PORTS \"8080\" \"http\")" text))))
    (sldb-quit))
  (clrust-test-wait "the debugger to close" (lambda () (not (buffer-live-p debugger))))
  (princ "ok   quitting the debugger returns to the editor\n"))

(clrust-test-check "the Lisp is still there afterwards"
                   (equal (slime-eval '(rust-user::fib 20)) 6765))

(slime-quit-lisp)
(clrust-test-wait "the Lisp to exit" (lambda () (not (slime-connected-p))) 20)
(princ (format "%s\n" (if (zerop clrust-test-failures)
                          "emacs: all checks passed"
                        (format "emacs: %d check(s) FAILED" clrust-test-failures))))
(kill-emacs (if (zerop clrust-test-failures) 0 1))

;;; emacs-test.el ends here
