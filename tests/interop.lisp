;;;; interop.lisp -- the parts of clrust that rustc cannot check for us:
;;;; calls in both directions, panics as conditions, restarts, macros,
;;;; redefinition. Run by tests/run.sh:
;;;;
;;;;   sbcl --non-interactive --load tests/interop.lisp

(require :asdf)
(asdf:load-asd (merge-pathnames "../clrust.asd" (or *load-truename* *default-pathname-defaults*)))
(handler-bind ((warning #'muffle-warning))
  (asdf:load-system :clrust))

(defpackage :clrust-interop-test (:use :cl))
(in-package :clrust-interop-test)

(defvar *failures* 0)
(defvar *checks* 0)

(defmacro check (description form &optional (expected t))
  `(let ((got (handler-case ,form
                (error (e) (list :signaled (type-of e) (princ-to-string e))))))
     (incf *checks*)
     (unless (equalp got ,expected)
       (incf *failures*)
       (format t "FAIL ~A~%  expected: ~S~%  got:      ~S~%" ,description ,expected got))))

(defmacro panic-message (form)
  `(handler-case (progn ,form :no-panic)
     (rust:rust-panic (p) (rust:panic-message p))))

(defmacro compile-error (source)
  "The first line of the error that compiling SOURCE gives, or :COMPILED."
  `(handler-case (progn (rust:eval ,source :package :clrust-interop-test) :compiled)
     (rust:rust-compile-error (e)
       (let ((text (princ-to-string e)))
         (subseq text 0 (position #\Newline text))))))

;;; ------------------------------------------------------------------
;;; Lisp calls Rust

(rust:rust "
fn add(a: u32, b: u32) -> u32 { a.wrapping_add(b) }

#[derive(Debug, Clone, Copy, PartialEq)]
struct Point { x: i32, y: i32 }

impl Point {
    fn new(x: i32, y: i32) -> Point { Point { x, y } }
    fn dot(&self, other: &Point) -> i32 { self.x * other.x + self.y * other.y }
    fn shift(&mut self, dx: i32) { self.x += dx; }
}

#[derive(Debug)]
enum Shape { Circle(f64), Square { side: f64 }, Empty }

fn area(s: &Shape) -> f64 {
    match s { Shape::Circle(r) => 3.0 * r * r, Shape::Square { side } => side * side, Shape::Empty => 0.0 }
}

fn sum(xs: &[i64]) -> i64 { xs.iter().sum() }
fn greet(name: &str) -> String { format!(\"hello, {}\", name) }
fn maybe(n: i32) -> Option<i32> { if n > 0 { Some(n) } else { None } }
")

(check "a fn is a function" (add 1 2) 3)
(check "wrapping arithmetic" (add 4294967295 2) 1)
(check "it is compiled" (compiled-function-p #'add))
(check "its docstring is its signature" (documentation 'add 'function) "fn add(a: u32, b: u32) -> u32")
(check "argument types are checked at the boundary"
       (handler-case (add 1 (read-from-string "\"two\"")) (type-error () :type-error))
       :type-error)
(check "structs: keyword constructor and accessors"
       (let ((p (make-point :x 3 :y 4))) (list (point-x p) (point-y p) (point-p p)))
       '(3 4 t))
(check "methods" (point.dot (point.new 1 2) (make-point :x 3 :y 4)) 11)
(check "&mut self mutates the caller's object"
       (let ((p (make-point :x 1 :y 1))) (point.shift p 10) (point-x p))
       11)
(check "structs print the way {:?} prints them"
       (princ-to-string (make-point :x 3 :y 4)) "#<Point { x: 3, y: 4 }>")
(check "enums: data variants are structs, unit variants keywords"
       (list (area (make-shape-circle 2d0)) (area (make-shape-square :side 3d0)) (area :empty))
       '(12d0 9d0 0d0))
(check "slices take any vector" (sum (vector 1 2 3)) 6)
(check "&str takes any string, String comes back a string" (greet "lisp") "hello, lisp")
(check "Option<T>" (list (rust:some-value (maybe 5)) (maybe -1)) '(5 :none))

;;; ------------------------------------------------------------------
;;; Rust calls Lisp

(defun shout (s) (string-upcase s))

(rust:rust "
extern \"Lisp\" {
    #[link_name = \"cl:gcd\"]
    fn gcd(a: i64, b: i64) -> i64;
    fn shout(s: &str) -> String;
    #[link_name = \"cl:length\"]
    fn bad_length(s: &str) -> String;
}

fn simplify(n: i64, d: i64) -> (i64, i64) { let g = gcd(n, d); (n / g, d / g) }
fn loud(name: &str) -> String { format!(\"{}!\", shout(name)) }
fn lying() -> usize { bad_length(\"abc\").len() }

fn factorial(n: u32) -> u128 {
    let x: u128 = lisp!(\"(reduce #'* (loop for i from 1 to n collect i))\");
    x
}
")

(check "extern \"Lisp\" with link_name" (simplify 12 18) #(2 3))
(check "extern \"Lisp\" by Rust name" (loud "hey") "HEY!")
(check "lisp!(...) sees Rust locals" (factorial 20) 2432902008176640000)
(check "a Lisp function that breaks its declared type is caught"
       (panic-message (lying))
       "Lisp returned 3, but Rust was promised `String`")

;;; ------------------------------------------------------------------
;;; Panics are conditions, with restarts

(rust:rust "
fn must(o: Option<i32>) -> i32 { o.unwrap() + 1 }
fn add8(a: u8, b: u8) -> u8 { a + b }
fn third_of(v: &Vec<i32>) -> i32 { v[2] }
fn boom() -> i32 { panic!(\"oh no: {}\", 42) }
fn divide(a: i32, b: i32) -> i32 { a / b }
")

(check "unwrap on None panics"
       (panic-message (must :none)) "called `Option::unwrap()` on a `None` value")
(check "panic! formats its message" (panic-message (boom)) "oh no: 42")
(check "overflow panics" (panic-message (add8 200 100)) "attempt to add with overflow")
(check "division by zero panics" (panic-message (divide 1 0)) "attempt to divide by zero")
(check "a panic is an ERROR" (handler-case (boom) (error () :caught)) :caught)
(check "USE-VALUE supplies the value and the computation carries on"
       (handler-bind ((rust:rust-panic (lambda (c) (declare (ignore c)) (use-value 41))))
         (must :none))
       42)
(check "WRAP continues an overflow the way a release build would"
       (handler-bind ((rust:rust-panic (lambda (c) (declare (ignore c)) (invoke-restart 'rust:wrap))))
         (add8 200 100))
       44)
(check "USE-INDEX retries an index"
       (handler-bind ((rust:rust-panic (lambda (c) (declare (ignore c))
                                         (invoke-restart 'clrust::use-index 0))))
         (third-of (make-array 2 :initial-contents '(7 8) :adjustable t :fill-pointer t)))
       7)
(check "the restarts on offer for an overflow"
       (block found
         (handler-bind ((rust:rust-panic
                          (lambda (c)
                            (return-from found
                              (subseq (mapcar #'restart-name (compute-restarts c)) 0 2)))))
           (add8 200 100)))
       '(rust:wrap use-value))

;;; ------------------------------------------------------------------
;;; Macros: Lisp writing Rust

(rust:define-rust-macro square (x) `(:binary :mul ,x ,x))
(rust:define-rust-macro unless (condition body) `(:if (:unary :not ,condition) ,body nil))
(rust:define-rust-macro shout_lit (s) (format nil "~S" (string-upcase (second s))))

(rust:rust "
fn hyp2(a: i32, b: i32) -> i32 { square!(a) + square!(b + 1) }
fn floor_at(n: i32, floor: i32) -> i32 { let mut r = n; unless!(n >= floor, { r = floor; }); r }
fn banner() -> &'static str { shout_lit!(\"quiet\") }
")

(check "a Rust macro defined in Lisp, returning a syntax tree" (hyp2 3 4) 34)
(check "a statement-shaped macro" (list (floor-at 3 10) (floor-at 30 10)) '(10 30))
(check "a macro returning Rust source text" (banner) "QUIET")

(defmacro define-adders (&rest ns)
  `(rust:rust ,@(loop for n in ns collect (format nil "fn add_~D(x: i64) -> i64 { x + ~D }" n n))))
(define-adders 1 10 100)

(check "a Lisp macro that generates Rust functions" (list (add-1 1) (add-10 1) (add-100 1)) '(2 11 101))
(check "RUST:PARSE shows the tree macros work on"
       (rust:parse "a + 1") '((:binary :add (:path ("a") nil) (:lit-int 1 nil))))

;;; ------------------------------------------------------------------
;;; Redefinition

(rust:rust "fn price() -> u32 { 100 }  fn total(n: u32) -> u32 { n * price() }")
(check "before" (total 3) 300)
(rust:rust "fn price() -> u32 { 250 }")
(check "callers see a redefined function at once" (total 3) 750)

(handler-bind ((warning #'muffle-warning))
  (let ((*error-output* (make-broadcast-stream)))
    (rust:eval "struct Point { x: i32, y: i32, z: i32 }" :package :clrust-interop-test)
    (rust:eval "impl Point { fn sum(&self) -> i32 { self.x + self.y + self.z } }"
               :package :clrust-interop-test)))
(check "a struct can be redefined with another shape"
       (point.sum (make-point :x 1 :y 2 :z 3)) 6)

;;; ------------------------------------------------------------------
;;; The API

(check "RUST:EVAL returns the value and its Rust type"
       (multiple-value-list (rust:eval "add(40, 2) + 1" :package :clrust-interop-test))
       '(43 "u32"))
(check "let at the top level persists"
       (progn (rust:eval "let kept = vec![1, 2, 3];" :package :clrust-interop-test)
              (rust:eval "kept.len() + kept[0] as usize" :package :clrust-interop-test))
       4)
(check "RUST:EXPAND prints the Lisp"
       (let ((rust:*crate-package* (find-package :clrust-interop-test)))
         (and (search "(ldb (byte 32 0) (+ a b))"
                      (with-output-to-string (out)
                        (rust:expand "fn again(a: u32, b: u32) -> u32 { a.wrapping_add(b) }"
                                     :stream out)))
              t)))
(check "a type error is a compile error, with rustc's wording"
       (compile-error "let x: i32 = \"hello\";") "error: mismatched types: expected `i32`, found `&str`")
(check "an unknown name" (compile-error "fn f() -> i32 { nope }")
       "error: cannot find value `nope` in this scope")
(check "mutating without mut"
       (and (search "not declared as mutable" (compile-error "let v = vec![1]; v.push(2);")) t))
(check "a failed compile defines nothing"
       (progn (compile-error "fn half_baked() -> i32 { 1 }  fn other() -> i32 { nope }")
              (fboundp 'half-baked))
       nil)
(check "a Rust fn does not clobber the Lisp function of the same name"
       (progn (handler-bind ((warning #'muffle-warning))
                (let ((*error-output* (make-broadcast-stream)))
                  (rust:eval "fn list(n: i32) -> i32 { n }" :package :clrust-interop-test)))
              (list (funcall (find-symbol "LIST" :clrust-interop-test) 5) (cl:list 5)))
       '(5 (5)))

(format t "~:[FAIL~;ok  ~] interop (~D checks~@[, ~D failed~])~%"
        (zerop *failures*) *checks* (and (plusp *failures*) *failures*))
(sb-ext:exit :code (if (zerop *failures*) 0 1))
