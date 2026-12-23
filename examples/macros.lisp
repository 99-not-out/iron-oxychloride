;;;; macros.lisp -- Lisp writing Rust.
;;;;
;;;; Rust source is just data to Lisp, so DEFMACRO is a proc-macro system.
;;;; Load this from the Lisp REPL, or compile it with C-c C-k in Emacs:
;;;;
;;;;   (load "examples/macros.lisp")

(in-package :rust-user)

;;; 1. RUST:RUST compiles Rust from inside a Lisp file. The functions are
;;;    ordinary definitions in the current package.

(rust:rust "
fn triangle(n: u64) -> u64 {
    n * (n + 1) / 2
}")

;;; 2. A Rust macro, written in Lisp. Its arguments arrive as syntax trees
;;;    -- (rust:parse \"a + 1\") shows what they look like -- and it returns
;;;    the tree to compile in their place.

(rust:define-rust-macro square (x)
  `(:binary :mul ,x ,x))

(rust:define-rust-macro unless (condition body)
  `(:if (:unary :not ,condition) ,body nil))

(rust:rust "
fn hypot2(a: i64, b: i64) -> i64 {
    square!(a) + square!(b)
}

fn clamp_low(n: i64, floor: i64) -> i64 {
    let mut result = n;
    unless!(n >= floor, { result = floor; });
    result
}")

;;; 3. A Lisp macro that writes Rust source text, one function per unit.

(defmacro define-converters (&rest specs)
  "Each spec is (from to factor): defines fn FROM_to_TO(x: f64) -> f64."
  `(rust:rust
    ,@(loop for (from to factor) in specs
            collect (format nil "fn ~(~A~)_to_~(~A~)(x: f64) -> f64 { x * ~F }"
                            from to factor))))

(define-converters
  (miles km 1.609344)
  (km miles 0.621371192)
  (pounds kg 0.45359237))

;;; 4. And the other direction: a Lisp function, called from Rust.

(defun roman (n)
  "N as a Roman numeral. FORMAT has had this since 1984."
  (format nil "~@R" n))

(rust:rust "
extern \"Lisp\" {
    fn roman(n: u32) -> String;
}

fn caption(year: u32) -> String {
    format!(\"MADE IN {}\", roman(year))
}")

(defun tour ()
  (format t "~&triangle(100) = ~D~%" (triangle 100))
  (format t "hypot2(3, 4)  = ~D~%" (hypot2 3 4))
  (format t "clamp_low     = ~D ~D~%" (clamp-low 5 10) (clamp-low 50 10))
  (format t "26.2 miles    = ~,2F km~%" (miles-to-km 26.2d0))
  (format t "~A~%" (caption 2026)))
