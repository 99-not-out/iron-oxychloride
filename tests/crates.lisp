;;;; crates.lisp -- which crates a package needs, which version of each, and with
;;;; which of its features: what `cargo tree` answers, asked of clrust
;;;; (docs/adr/0029). Run by tests/run.sh, for the lines of the files
;;;; tests/crates/*.in that begin with `tree`:
;;;;
;;;;   CLRUST_TREE='yard --features hoist' sbcl --non-interactive --load tests/crates.lisp
;;;;
;;;; says it of the package in the directory `yard`, a line for each crate:
;;;;
;;;;   bolt v1.2.0|brass,default,plain,thread,zinc

(require :asdf)
(asdf:load-asd (merge-pathnames "../clrust.asd" (or *load-truename* *default-pathname-defaults*)))
(handler-bind ((warning #'muffle-warning))
  (asdf:load-system :clrust))

(in-package :clrust.compiler)

(defun tree-lines (pkg)
  "A line for PKG and for each crate that it needs, in order."
  (let ((seen '()))
    (labels ((visit (pkg)
               (unless (member pkg seen)
                 (push pkg seen)
                 (mapc #'visit (mapcar #'cdr (pkg-edges pkg))))))
      (visit pkg))
    (sort (loop for pkg in seen
                collect (format nil "~A v~A|~{~A~^,~}" (pkg-name pkg) (pkg-version-text pkg)
                                (sort (copy-list (pkg-enabled pkg)) #'string<)))
          #'string<)))

(multiple-value-bind (words options)
    (take-package-options (remove "" (split-at #\Space (sb-ext:posix-getenv "CLRUST_TREE"))
                                  :test #'string=))
  (handler-case
      (format t "~{~A~%~}" (tree-lines (apply #'resolve-package (first words) :allow-other-keys t options)))
    (error (e) (format t "error: ~A~%" e) (sb-ext:exit :code 1))))
