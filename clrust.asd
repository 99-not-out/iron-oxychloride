;;;; clrust -- Rust, compiled to Common Lisp.
;;;; Every Rust fn becomes an ordinary CL function, compiled to native code by SBCL.

;;; What compiled Rust calls while it runs. It needs nothing of the compiler,
;;; and tests/runtime-alone.lisp loads it by itself to see that it does not.
(asdf:defsystem "clrust/runtime"
  :description "What compiled Rust calls while it runs."
  :version "0.1.0"
  :license "Unlicense"
  :depends-on ("sb-posix" "sb-bsd-sockets") ; (SBCL's own, which come with it)
  :serial t
  :pathname "src/runtime/"
  :components ((:file "package")
               (:file "runtime")
               (:file "rt-values")
               (:file "rt-format")
               (:file "rt-output")
               (:file "rt-path")
               (:file "rt-io")
               (:file "rt-collections")
               (:file "rt-ranges")
               (:file "rt-hash")
               (:file "rt-rc")
               (:file "rt-pointers")
               (:file "rt-threads")
               (:file "rt-sync")
               (:file "rt-time")
               (:file "rt-once")
               (:file "rt-process")
               (:file "rt-net")
               (:file "rt-futures")
               (:file "rt-async")
               (:file "rt-test")
               (:file "rt-main")))

;;; The compiler, the prompt, the command line and the editor's entry points.
;;; The files are in the order that they are loaded in, which is not quite
;;; the order of the directories: what is lent for how long is read before
;;; there are types, and the library's methods are there before the checker.
(asdf:defsystem "clrust"
  :description "A Rust front end for Common Lisp: each fn becomes a DEFUN."
  :version "0.1.0"
  :license "Unlicense"
  :depends-on ("clrust/runtime")
  :serial t
  :pathname "src/"
  :components ((:file "package")
               (:file "syntax/lexer")
               (:file "syntax/nodes")
               (:file "syntax/cfg")
               (:file "syntax/parser")
               (:file "syntax/parse-expr")
               (:file "syntax/macros")
               (:file "ownership/lifetimes")
               (:file "check/types")
               (:file "syntax/proc-macros")
               (:file "check/names")
               (:file "check/modules")
               (:file "library/functions")
               (:file "library/layouts")
               (:file "library/builtins")
               (:file "library/type-names")
               (:file "library/builtins-io")
               (:file "library/builtins-hash")
               (:file "library/builtins-collections")
               (:file "library/builtins-ranges")
               (:file "library/builtins-rc")
               (:file "library/builtins-time")
               (:file "library/builtins-threads")
               (:file "library/builtins-once")
               (:file "library/builtins-process")
               (:file "library/builtins-net")
               (:file "library/builtins-pointers")
               (:file "check/typeck")
               (:file "check/traits")
               (:file "check/generics")
               (:file "check/objects")
               (:file "check/check-expr")
               (:file "check/check-control")
               (:file "check/unsafety")
               (:file "ownership/moves")
               (:file "ownership/borrows")
               (:file "ownership/drops")
               (:file "backend/codegen")
               (:file "backend/gen-compare")
               (:file "backend/gen-clone")
               (:file "backend/gen-hash")
               (:file "backend/gen-pointers")
               (:file "backend/gen-expr")
               (:file "backend/gen-items")
               (:file "backend/gen-traits")
               (:file "tools/driver")
               (:file "tools/late")
               (:file "tools/toml")
               (:file "tools/cargo")
               (:file "tools/build-scripts")
               (:file "tools/kept")
               (:file "tools/crates")
               (:file "tools/executables")
               (:file "tools/macroexpand")
               (:file "tools/repl")
               (:file "tools/emacs")
               (:file "tools/cli")
               ;; (the library's own Rust is read by what reads a program)
               (:file "library/declare")))
