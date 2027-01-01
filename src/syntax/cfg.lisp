;;;; cfg.lisp -- conditional compilation: what #[cfg(...)] and cfg!(...) ask,
;;;; and what the machine this Lisp runs on answers.

(in-package :clrust.compiler)

(defvar *overflow-checks*)              ; codegen.lisp; `debug_assertions` asks it

(defun host-cfg ()
  "This machine as `rustc --print cfg` describes one: a list of the names
that are set, as strings, and of (name . value) for those with a value."
  (flet ((feature (&rest choices)
           ;; the value beside the first feature that this Lisp has
           (loop for (feature value) on choices by #'cddr
                 when (or (eq feature t) (member feature *features*))
                   return value)))
    (let* ((os (feature :darwin "macos" :linux "linux" :win32 "windows" :freebsd "freebsd"
                        :openbsd "openbsd" :netbsd "netbsd" :sunos "solaris" t "unknown"))
           (windows (string= os "windows"))
           (family (if windows "windows" "unix")))
      (list* family
            (cons "target_family" family)
            (cons "target_os" os)
            (cons "target_arch"
                  (feature :x86-64 "x86_64" :arm64 "aarch64" :x86 "x86" :arm "arm"
                           :riscv (if (= sb-vm:n-word-bits 64) "riscv64" "riscv32")
                           :ppc64 "powerpc64" :ppc "powerpc" t "unknown"))
            (cons "target_vendor" (cond ((string= os "macos") "apple") (windows "pc") (t "unknown")))
            (cons "target_env" (cond ((string= os "linux") "gnu") (windows "msvc") (t "")))
            (cons "target_pointer_width" (princ-to-string sb-vm:n-word-bits))
            (cons "target_endian" (if (member :big-endian *features*) "big" "little"))
            ;; a panic is a condition: it unwinds
            (cons "panic" "unwind")
            ;; (on a machine of 64 bits rustc names all of these)
            (loop for width in (if (= sb-vm:n-word-bits 64)
                                   '("8" "16" "32" "64" "128" "ptr")
                                   '("8" "16" "32" "ptr"))
                  collect (cons "target_has_atomic" width))))))

(defvar *cfg* (host-cfg)
  "What #[cfg(...)] and cfg!(...) are asked of, when Rust is compiled: a list
of the names that are set, as strings (\"unix\"), and of (name . value) pairs
for those with a value ((\"target_os\" . \"macos\")). It starts as this
machine. To turn a feature on, bind it with (\"feature\" . \"NAME\") added.
`debug_assertions` is not in the list: that is *OVERFLOW-CHECKS*.")

(defvar *crate-environment* '()
  "What the manifest of the crate that is being compiled gives `env!` and
`option_env!` to see, as cargo gives it: ((\"CARGO_PKG_VERSION\" . \"1.4.2\") ...).")

(defvar *environment-asked* '()
  "What `env!` and `option_env!` found in the environment of this process, and
not in *CRATE-ENVIRONMENT*: ((name . value) ...), and no value where there was none.")

(defun environment-value (name)
  "What NAME is, for the Rust that is being compiled."
  (cond ((cdr (assoc name *crate-environment* :test #'string=)))
        (t (let ((value (uiop:getenv name)))
             (pushnew (cons name value) *environment-asked* :test #'equal)
             value))))

(defun cfg-holds-p (condition)
  "Does CONDITION, as PARSE-CFG-CONDITION read it, hold under *CFG*?"
  (ecase (car condition)
    (:lit (second condition))
    (:not (not (cfg-holds-p (second condition))))
    (:all (every #'cfg-holds-p (rest condition)))
    (:any (and (cl:some #'cfg-holds-p (rest condition)) t))
    (:flag (let ((name (second condition)))
             (and (if (string= name "debug_assertions")
                      *overflow-checks*
                      (member name *cfg* :test #'equal))
                  t)))
    (:is (and (member (cons (second condition) (third condition)) *cfg* :test #'equal) t))))
