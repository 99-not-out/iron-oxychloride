;;; init.el --- an Emacs set up for showing clrust  -*- lexical-binding: t -*-

;; Used by bin/clrust-emacs, which runs
;;
;;     emacs --init-directory=<this directory>
;;
;; so this is a complete, separate Emacs configuration.  Your own ~/.emacs.d
;; is neither read nor written: the packages (SLIME, rust-mode) are
;; installed under ./elpa, and everything else Emacs wants to save lands
;; in this directory too.
;;
;; To use clrust from your own Emacs instead, see the end of the README.

(defconst clrust-demo-directory (file-name-as-directory user-emacs-directory))

;;; Keep Emacs from leaving things around

(setq custom-file (expand-file-name "custom.el" clrust-demo-directory)
      make-backup-files nil
      auto-save-default nil
      create-lockfiles nil
      inhibit-startup-screen t
      initial-scratch-message nil
      ring-bell-function #'ignore
      use-short-answers t)

;;; Packages: SLIME and rust-mode, from GNU's package archives

(require 'package)
(setq package-user-dir (expand-file-name "elpa" clrust-demo-directory))
(package-initialize)

(defconst clrust-demo-packages '(slime rust-mode))

(defun clrust-demo-install-packages ()
  "Install the packages this setup needs.  Needs the network, once."
  (unless (cl-every #'package-installed-p clrust-demo-packages)
    (unwind-protect
        (progn
          (package-refresh-contents)
          (dolist (package clrust-demo-packages)
            (unless (package-installed-p package)
              (package-install package))))
      (clrust-demo-stop-gpg-agent))))

(defun clrust-demo-stop-gpg-agent ()
  "Stop the gpg-agent that checking the packages' signatures started.
package.el gives it a home of its own under elpa/, so this touches nothing
of yours -- but nothing else would ever stop it either."
  (let ((home (expand-file-name "gnupg" package-user-dir)))
    (when (and (file-directory-p home) (executable-find "gpgconf"))
      (ignore-errors
        (call-process "gpgconf" nil nil nil "--homedir" home "--kill" "all")))))

(defun clrust-demo-setup ()
  "First-run setup: install the packages, then compile the Lisp side."
  (clrust-demo-install-packages)
  (clrust-demo-configure)
  (message "Compiling clrust and SLIME's Lisp side...")
  (clrust-warm-up)
  (message "Ready."))

;;; clrust itself

(defun clrust-demo-configure ()
  (require 'slime)
  (slime-setup '(slime-fancy))
  (require 'rust-mode)
  (load (expand-file-name "clrust" clrust-demo-directory) nil t)
  (setq clrust-swank-fasl-directory (expand-file-name "swank-fasl" clrust-demo-directory)
        clrust-show-key-hints t
        slime-kill-without-query-p t
        ;; C-c C-k in a Lisp buffer: keep the compiled file out of the source tree
        slime-compile-file-options
        (list :fasl-directory (expand-file-name "fasl/" clrust-demo-directory))
        slime-repl-history-file (expand-file-name "slime-history.eld" clrust-demo-directory)
        rust-format-on-save nil)
  (add-hook 'rust-mode-hook #'clrust-mode))

(defun clrust-demo-start ()
  "Open the demo file, unless a file was named, and start the Lisp beside it."
  (unless (buffer-file-name)
    (find-file (expand-file-name "examples/demo.rs" clrust-home)))
  (let ((source-window (selected-window)))
    (add-hook 'slime-connected-hook
              (lambda ()
                ;; the REPL takes the focus when it appears; hand it back
                (run-at-time 0 nil (lambda ()
                                     (when (window-live-p source-window)
                                       (select-window source-window)))))
              95)
    (clrust-slime)))

(cond (noninteractive)                  ; bin/clrust-emacs --setup calls in
      ((cl-every #'package-installed-p clrust-demo-packages)
       (clrust-demo-configure)
       (menu-bar-mode -1)
       (column-number-mode 1)
       (show-paren-mode 1)
       (add-hook 'emacs-startup-hook #'clrust-demo-start))
      (t
       (message "Run bin/clrust-emacs once to install SLIME and rust-mode.")))

;;; init.el ends here
