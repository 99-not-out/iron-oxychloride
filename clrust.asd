;;;; clrust -- Rust, compiled to Common Lisp.
;;;; Every Rust fn becomes an ordinary CL function, compiled to native code by SBCL.

(asdf:defsystem "clrust"
  :description "A Rust front end for Common Lisp: each fn becomes a DEFUN."
  :version "0.1.0"
  :license "Unlicense"
  :serial t
  :pathname "src/"
  :components ((:file "package")
               (:file "lexer")
               (:file "runtime")
               (:file "rt-values")
               (:file "rt-format")
               (:file "rt-output")
               (:file "rt-path")
               (:file "rt-io")
               (:file "rt-hash")
               (:file "rt-rc")
               (:file "rt-threads")
               (:file "rt-sync")
               (:file "rt-time")
               (:file "cfg")
               (:file "parser")
               (:file "parse-expr")
               (:file "lifetimes")
               (:file "types")
               (:file "builtins")
               (:file "builtins-io")
               (:file "builtins-hash")
               (:file "builtins-rc")
               (:file "builtins-time")
               (:file "builtins-threads")
               (:file "typeck")
               (:file "traits")
               (:file "generics")
               (:file "check-expr")
               (:file "check-control")
               (:file "moves")
               (:file "borrows")
               (:file "drops")
               (:file "codegen")
               (:file "gen-expr")
               (:file "gen-items")
               (:file "gen-traits")
               (:file "driver")
               (:file "repl")
               (:file "emacs")
               (:file "cli")))
