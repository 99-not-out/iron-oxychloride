;;;; package.lisp

(defpackage :clrust
  (:nicknames :rust)
  (:use :cl)
  ;; We define our own SOME (Option::Some), and a Rust-flavoured LOAD and EVAL.
  (:shadow #:some #:load #:eval)
  (:export
   ;; --- driver API
   #:rust                               ; macro: (rust "fn add(a: u32, b: u32) -> u32 { a + b }")
   #:load                               ; (rust:load "demo.rs")
   #:run                                ; (rust:run "demo.rs")  => load, then call main
   #:eval                               ; (rust:eval "add(1, 2)") => 3
   #:expand                             ; (rust:expand "fn ...") => prints the generated Lisp
   #:parse                              ; (rust:parse "fn ...")  => the s-expression AST
   #:repl                               ; (rust:repl)            => rust> prompt
   #:build                              ; (rust:build "demo.rs" "demo") => executable
   #:define-rust-macro                  ; defmacro as a proc-macro system
   #:*crate-package*
   #:*overflow-checks*
   #:*cfg*                              ; what #[cfg(...)] is asked of: this machine, to begin with
   #:*args*                             ; what std::env::args() yields
   #:*debug-codegen*
   ;; --- conditions
   #:rust-panic
   #:panic-message
   #:rust-compile-error
   ;; --- runtime values that Lisp code may want to build or take apart
   #:some #:some-p #:some-value
   #:ok #:ok-p #:ok-value
   #:err #:err-p #:err-value
   #:panic
   #:debug-string
   #:display-string
   #:locative #:loc-value
   #:use-value #:wrap))

;;; The default "crate": where Rust definitions land unless told otherwise.
;;; It uses CL so that a Lisp programmer can (in-package :rust-user) and call
;;; Rust functions unqualified, and so that lisp!("...") reads naturally.
(defpackage :rust-user
  (:use :cl))
