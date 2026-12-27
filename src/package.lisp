;;;; package.lisp

(defpackage :clrust
  (:nicknames :rust)
  (:use :cl)
  ;; We define our own SOME (Option::Some), a Rust-flavoured LOAD and EVAL,
  ;; and MACROEXPAND and MACROEXPAND-1 for the macros of Rust.
  (:shadow #:some #:load #:eval #:macroexpand #:macroexpand-1)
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
   #:test                               ; (rust:test "tides.rs") => compile with its #[test]s, run them
   #:run-tests                          ; (rust:run-tests)       => run the #[test]s compiled so far
   #:define-rust-macro                  ; defmacro as a proc-macro system
   #:macroexpand-1                      ; (rust:macroexpand-1 "twice!(a + 1)") => what the macro writes
   #:macroexpand                        ; ... and again, while that is a macro call itself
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
   #:make-hash-map                      ; a HashMap: a hash table under Rust's `==`
   #:make-hash-set                      ; a HashSet: one that holds each element under itself
   #:make-btree-map                     ; a BTreeMap: a row of keys in order, with their values
   #:make-btree-set                     ; a BTreeSet: such a row, with no values
   #:sorted-map-p                       ; is it either?
   #:sorted-get                         ; GETHASH for those: (sorted-get key map), and SETF of it
   #:sorted-remove                      ; REMHASH
   #:sorted-count                       ; HASH-TABLE-COUNT
   #:do-sorted                          ; (do-sorted (key value map) ...), in the order of the keys
   #:make-rc #:rc-value #:rc-strong-count ; an Rc: (make-rc value) has one owner, the caller
   #:make-ref-cell #:ref-cell-value     ; a RefCell or a Cell; a OnceLock, when something is in it
   #:lazy-value                         ; what a LazyLock holds, which is made if nothing looked before
   #:local-key-value                    ; the calling thread's own of what `thread_local!` declares
   #:drop-value                         ; what an owner does when it is done with a value
   ;; --- the restarts of a panic, for INVOKE-RESTART: see docs/beyond-rust.md
   #:use-value #:wrap #:use-index))

;;; The default "crate": where Rust definitions land unless told otherwise.
;;; It uses CL so that a Lisp programmer can (in-package :rust-user) and call
;;; Rust functions unqualified, and so that lisp!("...") reads naturally.
(defpackage :rust-user
  (:use :cl))
