;;;; package.lisp -- the compiler's package
;;;;
;;;; The compiler, the prompt, the command line and the editor's entry points
;;;; are in one package: they use each other's internals throughout. CLRUST is
;;;; another name for it, which is what the one package of clrust was called
;;;; before: so `clrust::name` still reads for whatever the compiler defines
;;;; or takes from the runtime (the rest of the runtime's is
;;;; `clrust.runtime::name`), and `clrust:name` for the names of the
;;;; interface, which are exported from here as they are from RUST.
;;;;
;;;; It uses the runtime's package: what the runtime promises to compiled
;;;; code, which is its exports in src/runtime/package.lisp, is what the
;;;; compiler may write into compiled code. See docs/adr/0018.

(defpackage :clrust.compiler
  (:nicknames :clrust)
  (:use :cl :rust :clrust.runtime)
  ;; (RUST's SOME, LOAD, EVAL, MACROEXPAND and MACROEXPAND-1, not Lisp's:
  ;; write cl:eval for Lisp's)
  (:shadowing-import-from :rust #:some #:load #:eval #:macroexpand #:macroexpand-1)
  ;; What the compiler takes of the runtime's that is no promise to compiled
  ;; code. It is what the two keep between them: the table of structs and
  ;; enums, which the compiler fills and the runtime prints values by; the
  ;; variables that say which thread is running and whether it is panicking,
  ;; which the compiler binds around a program; and a few helpers that both
  ;; have a use for. A name that is missing here is a warning when the
  ;; compiler is built, of a function or a variable that is not defined.
  (:import-from :clrust.runtime
   #:**main-thread** #:**program-owns-process** #:*error-kinds* #:*more-environment* #:*panicking* #:*this-thread*
   #:*thread-locals* #:*type-writer* #:+duration-max+ #:adt #:adt-consts #:adt-copy-p #:adt-ctor
   #:adt-derives #:adt-fields #:adt-functions #:adt-instance-of #:adt-instances #:adt-kind #:adt-methods
   #:adt-name #:adt-params #:adt-promised #:adt-repr #:adt-shape #:adt-style #:adt-sym #:adt-variants #:adt-view
   #:%done #:char-rank #:condvar #:copy-adt #:copy-field #:copy-variant #:debug-writer
   #:drop-thread-locals #:end-on-exhaustion #:exhaustion-words #:field #:field-accessor
   #:field-index #:field-name #:field-type #:field-view #:find-adt #:float-constant-form
   #:hash-set-p #:int-symbol #:iter-next #:lacking #:lazy #:lent #:loc-p #:make-adt
   #:once #:own-method #:panic-in-cleanup #:processors #:rc-cell-p #:receiver-p #:ref-cell-p
   #:report-thread-panic #:rust-enums #:settle-stack #:sorted-set-p
   #:utf8-length #:variant #:variant-ctor #:variant-default #:variant-disc #:variant-fields
   #:variant-index #:variant-keyword #:variant-name #:variant-of #:variant-style #:variant-sym
   #:variant-view #:write-debug #:write-escaped)
  ;; `clrust:eval` is `rust:eval`: the one symbol, still read by the old
  ;; name. (The names are RUST's own list, read when this file is.)
  (:export . #.(let ((names '()))
                 (do-external-symbols (symbol :rust (sort names #'string<))
                   (push (symbol-name symbol) names)))))
