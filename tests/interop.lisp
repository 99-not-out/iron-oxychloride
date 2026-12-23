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
;;; Traits are generic functions

(rust:rust "
trait Solid {
    fn volume(&self) -> f64;
    fn name(&self) -> String { String::from(\"solid\") }
    fn label(&self) -> String { format!(\"{} of volume {:.1}\", self.name(), self.volume()) }
    fn grow(&mut self, k: f64);
}

struct Cube { side: f64 }
struct Ball { r: f64 }

impl Solid for Cube {
    fn volume(&self) -> f64 { self.side * self.side * self.side }
    fn name(&self) -> String { String::from(\"cube\") }
    fn grow(&mut self, k: f64) { self.side *= k; }
}

impl Solid for Ball {
    fn volume(&self) -> f64 { 4.0 * self.r * self.r * self.r }
    fn grow(&mut self, k: f64) { self.r *= k; }
}

impl Solid for f64 {
    fn volume(&self) -> f64 { *self }
    fn grow(&mut self, k: f64) { *self *= k; }
}

impl std::fmt::Display for Cube {
    fn fmt(&self, f: &mut std::fmt::Formatter) -> std::fmt::Result { write!(f, \"[{}]\", self.side) }
}

impl std::ops::Add for Cube {
    type Output = Cube;
    fn add(self, other: Cube) -> Cube { Cube { side: self.side + other.side } }
}

fn label_of(s: &dyn Solid) -> String { s.label() }
fn total_volume(solids: &[Box<dyn Solid>]) -> f64 { solids.iter().map(|s| s.volume()).sum() }
fn double(s: &mut dyn Solid) { s.grow(2.0); }
fn cube_volume(c: &Cube) -> f64 { c.volume() }
fn lump() -> Box<dyn Solid> { Box::new(2.5) }
fn pile() -> Vec<Box<dyn Solid>> {
    vec![Box::new(Cube { side: 1.0 }), Box::new(Ball { r: 1.0 }), Box::new(0.5)]
}
")

(check "a trait method is a generic function" (typep #'solid.volume 'generic-function))
(check "whose docstring is the trait's signature"
       (documentation 'solid.volume 'function) "fn Solid::volume(&self) -> f64")
(check "an impl for a struct is a method on its class"
       (list (solid.volume (make-cube :side 2d0)) (solid.name (make-cube :side 2d0)))
       '(8d0 "cube"))
(check "a default method is the method for everything else"
       (list (solid.name (make-ball :r 1d0)) (solid.label (make-ball :r 1d0)))
       '("solid" "solid of volume 4.0"))
(check "an impl for a type that is not a struct is a plain function"
       (f64.solid.volume 2.5d0) 2.5d0)
(check "which a trait object finds by the Rust type it carries"
       (list (solid.volume (lump)) (solid.label (lump)))
       '(2.5d0 "solid of volume 2.5"))
(check "Rust calls through dyn Solid" (total-volume (pile)) 5.5d0)

;; a Lisp class joins the trait
(defclass blob () ((size :initarg :size :accessor size)))
(defmethod solid.volume ((b blob)) (size b))
(defmethod solid.grow ((b blob) k) (setf (size b) (* k (size b))) nil)

(check "a Lisp class joins a Rust trait by defining its methods"
       (label-of (make-instance 'blob :size 42d0)) "solid of volume 42.0")
(check "and sits in a Vec<Box<dyn Solid>> next to Rust values"
       (total-volume (vector (make-instance 'blob :size 1d0) (make-cube :side 2d0))) 9d0)
(check "&mut dyn Solid reaches the Lisp object"
       (let ((b (make-instance 'blob :size 3d0))) (double b) (size b))
       6d0)
(check "what does not implement the trait is refused, by CLOS"
       (handler-case (label-of "not a solid") (error () :refused))
       :refused)

;; method combination
(defmethod solid.volume :around ((c cube)) (* 10 (call-next-method)))
(check "an :around method wraps the Rust impl, for Rust callers as well"
       (list (solid.volume (make-cube :side 1d0))  ; from Lisp
             (cube-volume (make-cube :side 1d0))   ; from Rust that knows the type
             (label-of (make-cube :side 1d0))      ; through dyn, inside a default method
             (total-volume (pile)))
       '(10d0 10d0 "cube of volume 10.0" 14.5d0))
(remove-method #'solid.volume (find-method #'solid.volume '(:around) (list (find-class 'cube))))
(check "and comes off again" (cube-volume (make-cube :side 1d0)) 1d0)

;; the standard library's traits
(check "impl Display is what ~A prints; ~S still shows the structure"
       (format nil "~A ~S" (make-cube :side 2d0) (make-cube :side 2d0))
       "[2] #<Cube { side: 2.0 }>")
(check "an operator's impl is a function too"
       (cube-side (cube.add.add (make-cube :side 1d0) (make-cube :side 2d0))) 3d0)

;; redefinition
(rust:eval "impl Solid for Ball {
                fn volume(&self) -> f64 { 1.0 }
                fn name(&self) -> String { String::from(\"ball\") }
                fn grow(&mut self, k: f64) { self.r *= k; }
            }" :package :clrust-interop-test)
(check "an impl can be compiled again" (label-of (make-ball :r 5d0)) "ball of volume 1.0")
(rust:eval "impl Solid for Ball {
                fn volume(&self) -> f64 { 1.0 }
                fn grow(&mut self, k: f64) { self.r *= k; }
            }" :package :clrust-interop-test)
(check "an impl that stops overriding a default method gets the default back"
       (label-of (make-ball :r 5d0)) "solid of volume 1.0")
(rust:eval "trait Solid {
                fn volume(&self) -> f64;
                fn name(&self) -> String { String::from(\"solid\") }
                fn label(&self) -> String { format!(\"{} of volume {:.1}\", self.name(), self.volume()) }
                fn grow(&mut self, k: f64);
                fn heavy(&self) -> bool { self.volume() > 5.0 }
            }" :package :clrust-interop-test)
(check "a trait can gain a default method: Rust impls and Lisp classes all have it"
       (list (solid.heavy (make-cube :side 2d0))
             (solid.heavy (make-instance 'blob :size 1d0))
             (solid.heavy (lump))
             (rust:eval "Cube { side: 1.0 }.heavy() || 9.5.heavy()" :package :clrust-interop-test))
       '(t nil nil t))
(check "and the methods Lisp added are still there"
       (label-of (make-instance 'blob :size 7d0)) "solid of volume 7.0")

;; conversions and errors, seen from Lisp
(rust:rust "
use std::error::Error;
use std::fmt;

type Outcome<T> = Result<T, Box<dyn Error>>;

#[derive(Debug)]
struct Refused { code: i32 }

impl fmt::Display for Refused {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result { write!(f, \"refused with code {}\", self.code) }
}

impl Error for Refused {}

fn checked(text: &str) -> Outcome<i32> {
    let n: i32 = text.parse()?;
    if n < 0 { return Err(\"negative\".into()); }
    if n > 100 { return Err(Box::new(Refused { code: n })); }
    Ok(n)
}

fn explain(e: &dyn Error) -> String { format!(\"<{}>\", e) }

struct Metres(f64);
struct Feet(f64);

impl From<&Feet> for Metres { fn from(f: &Feet) -> Metres { Metres(f.0 * 0.3048) } }
impl From<Feet> for Metres { fn from(f: Feet) -> Metres { Metres(f.0 * 0.3048) } }
impl Into<f64> for Metres { fn into(self) -> f64 { self.0 } }

fn in_metres(feet: f64) -> f64 { Metres::from(Feet(feet)).into() }
")

(check "`?` passes a value on, or boxes the error it met"
       (list (rust:ok-value (checked "42"))
             (princ-to-string (rust:err-value (checked "4x")))
             (princ-to-string (rust:err-value (checked "-1")))
             (princ-to-string (rust:err-value (checked "500"))))
       '(42 "invalid digit found in string" "negative" "refused with code 500"))
(check "a boxed error says what it holds when printed readably"
       (list (prin1-to-string (rust:err-value (checked "-1")))
             (prin1-to-string (rust:err-value (checked "500"))))
       '("#<dyn \"negative\">" "#<Refused { code: 500 }>"))
(check "a struct that is an error can be passed for &dyn Error; so can a boxed one"
       (list (explain (make-refused :code 7)) (explain (rust:err-value (checked "-1"))))
       '("<refused with code 7>" "<negative>"))
(check "From for a type and for a reference to it are two functions; Into is one more"
       (list (and (fboundp 'metres.from<feet>.from) (fboundp 'metres.from<&feet>.from) t)
             (metres.into<f64>.into (metres.from<&feet>.from (make-feet 10d0)))
             (in-metres 100d0))
       '(t 3.048d0 30.48d0))

;; examples/solids.lisp is this section as a demo; keep it working
(load (merge-pathnames "../examples/solids.lisp" (or *load-truename* *default-pathname-defaults*)))
(check "the tour of examples/solids.lisp"
       (with-output-to-string (*standard-output*) (rust-user::solid-tour))
       "Rust's own solids
  [sphere of volume 4.19]
  [a 2x3x1 brick]
  [lump of volume 0.50]
a Lisp class, through Rust's default method and Rust's label()
  [cylinder of volume 6.28]
a list of solids is a solid
  [stack of 2 of volume 10.47]
Rust adds them all up: 27.44
the largest on Rust's shelf is the brick; with every sphere doubled, it is the sphere
who implements Solid? brick, cylinder, dyn-box, list, sphere
impl Display is what ~A prints: $12.50; ~S prints #<Money { pence: 1250 }>
an operator is a function: $15.50
")

;;; ------------------------------------------------------------------
;;; Generics: a Lisp function, and a Lisp struct, for each set of types in use

(rust:rust "
fn span<T: PartialOrd + Copy>(items: &[T]) -> (T, T) {
    let mut low = items[0];
    let mut high = items[0];
    for &item in items {
        if item < low { low = item; }
        if item > high { high = item; }
    }
    (low, high)
}

#[derive(Debug, Clone, PartialEq)]
struct Tagged<T> { tag: String, value: T }

impl<T: Clone> Tagged<T> {
    fn new(tag: &str, value: T) -> Tagged<T> { Tagged { tag: tag.to_string(), value } }
    fn pair(&self) -> (String, T) { (self.tag.clone(), self.value.clone()) }
}

trait Weigh { fn grams(&self) -> f64; }

impl<T: Copy + Into<f64>> Weigh for Tagged<T> {
    fn grams(&self) -> f64 { self.value.into() * 1000.0 }
}

fn ints() -> (i32, i32) { span(&[3, 9, 4]) }
fn floats() -> (f64, f64) { span(&[2.5, 0.5]) }
fn tagged() -> Tagged<i32> { Tagged::new(\"n\", 7) }
fn heavy() -> f64 { Tagged::new(\"kg\", 2.5).grams() + tagged().grams() }
")

(check "a generic fn, used with two types" (list (ints) (floats)) '(#(3 9) #(0.5d0 2.5d0)))
(check "each is a Lisp function of its own"
       (list (span<i32> (vector 5 1)) (span<f64> (vector 1d0)) (fboundp 'span))
       '(#(1 5) #(1d0 1d0) nil))
(check "whose docstring is its signature for those types"
       (documentation 'span<i32> 'function) "fn span::<i32>(items: &[i32]) -> (i32, i32)")
(check "a generic struct is a Lisp struct for each set of types"
       (let ((made (tagged)))
         (list (type-of made) (tagged<i32>-value made) (princ-to-string made)))
       '(tagged<i32> 7 "#<Tagged { tag: \"n\", value: 7 }>"))
(check "a method is there for the types Rust has used it with; naming it is using it"
       (list (fboundp 'tagged<i32>.pair)
             (functionp (rust:eval "Tagged::<i32>::pair" :package :clrust-interop-test))
             (tagged<i32>.pair (make-tagged<i32> :tag "t" :value 3)))
       '(nil t #("t" 3)))
(check "an impl for a generic struct is an impl for each one in use"
       (list (heavy) (weigh.grams (make-tagged<f64> :tag "x" :value 1.5d0)))
       '(9500d0 1500d0))
(check "using it with another type makes another function"
       (list (fboundp 'span<char>)
             (rust:eval "span(&['b', 'a', 'c'])" :package :clrust-interop-test)
             (and (fboundp 'span<char>) t))
       '(nil #(#\a #\c) t))
(check "a bound is checked where the function is used"
       (compile-error "span(&[String::new()])")
       "error: the trait bound `String: Copy` is not satisfied; `span` requires it")
(check "the type parameters have to follow from the call"
       (and (search "type annotations needed" (compile-error "let t = Tagged::new(\"x\", None);")) t))
(check "a mistake inside something generic names the types it was used with"
       (let ((text (handler-case
                       (progn (rust:eval "fn doubled<T>(x: T) -> T { x + x }  fn use_it() -> &'static str { doubled(\"a\") }"
                                         :package :clrust-interop-test)
                              "")
                     (rust:rust-compile-error (e) (princ-to-string e)))))
         (and (search "doubled::<&str>" text) t)))

(rust:rust "fn span<T: PartialOrd + Copy>(items: &[T]) -> (T, T) { (items[0], items[0]) }")
(check "redefining a generic fn remakes every function made from it"
       (list (ints) (floats) (span<char> (vector #\q #\a)))
       '(#(3 3) #(2.5d0 2.5d0) #(#\q #\q)))

;;; ------------------------------------------------------------------
;;; What #[cfg] is asked of, and what env::args() yields, are Lisp variables

(defun rustc-cfg ()
  "What `rustc --print cfg` says of this machine, in the shape of rust:*cfg*;
NIL when there is no rustc to ask."
  (ignore-errors
   (let ((text (with-output-to-string (out)
                 (sb-ext:run-program "rustc" '("--print" "cfg") :search t :output out :error nil))))
     (with-input-from-string (in text)
       (loop for line = (read-line in nil)
             while line
             collect (let ((split (position #\= line)))
                       (if split
                           (cons (subseq line 0 split) (string-trim "\"" (subseq line (1+ split))))
                           line)))))))

(defun cfg-answers (cfg)
  "What CFG says to the questions a program is likely to ask."
  (flet ((flag (name) (and (member name cfg :test #'equal) t)))
    (append (loop for name in '("target_os" "target_family" "target_arch" "target_endian"
                                "target_pointer_width" "target_vendor" "target_env")
                  collect (cons name (sort (loop for entry in cfg
                                                 when (and (consp entry) (equal (car entry) name))
                                                   collect (cdr entry))
                                           #'string<)))
            (list (list "unix" (flag "unix")) (list "windows" (flag "windows"))))))

(check "rust:*cfg* says of this machine what rustc says"
       (let ((theirs (rustc-cfg)))
         (if theirs
             (set-difference (cfg-answers rust:*cfg*) (cfg-answers theirs) :test #'equal)
             nil))
       nil)
(check "a condition is asked of rust:*cfg*, as it is bound when the Rust is compiled"
       (list (rust:eval "cfg!(feature = \"loud\")")
             (let ((rust:*cfg* (cons '("feature" . "loud") rust:*cfg*)))
               (rust:eval "cfg!(all(feature = \"loud\", not(feature = \"quiet\")))")))
       '(nil t))
(check "and so is what gets defined"
       (flet ((rig (cfg)
                (let ((rust:*cfg* cfg))
                  (rust:eval "#[cfg(rigged)] fn rig() -> u8 { 1 }  #[cfg(not(rigged))] fn rig() -> u8 { 2 }"
                             :package :clrust-interop-test))
                (funcall (find-symbol "RIG" :clrust-interop-test))))
         (list (rig (cons "rigged" rust:*cfg*)) (rig rust:*cfg*)))
       '(1 2))
(check "debug_assertions is rust:*overflow-checks*"
       (list (rust:eval "cfg!(debug_assertions)")
             (let ((rust:*overflow-checks* nil)) (rust:eval "cfg!(debug_assertions)")))
       '(t nil))

(check "env::args() yields rust:*args*"
       (let ((rust:*args* '("prog" "haul" "two words")))
         (rust:eval "std::env::args().collect::<Vec<String>>()"))
       #("prog" "haul" "two words"))
(check "which a Rust function called from Lisp sees"
       (progn (rust:eval "fn typed() -> usize { std::env::args().skip(1).map(|a| a.len()).sum() }"
                         :package :clrust-interop-test)
              (let ((rust:*args* '("prog" "ab" "cde")))
                (funcall (find-symbol "TYPED" :clrust-interop-test))))
       5)
(check "unbound, it is this process's own command line"
       (rust:eval "std::env::args().count()")
       (length sb-ext:*posix-argv*))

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
