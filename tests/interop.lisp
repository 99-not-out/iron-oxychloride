;;;; interop.lisp -- the parts of clrust that rustc cannot check for us:
;;;; calls in both directions, panics as conditions, restarts, macros,
;;;; redefinition. Run by tests/run.sh:
;;;;
;;;;   sbcl --non-interactive --load tests/interop.lisp

(require :asdf)
(require :sb-posix)                     ; to look at a file's permissions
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
;;; What is asked of the standard library and cannot be answered

(check "size_of says so for an enum with fields, rather than guess"
       (compile-error "enum Signal { Flag(u8), Lamp { on: bool } }
                       fn signal_bytes() -> usize { std::mem::size_of::<Signal>() }")
       "error: `size_of` is not known for `Signal`: nothing here is laid out in memory the way rustc would do it, and what it would make of this type is not worked out")
(check "... for a closure, whose size is what it captured"
       (and (search "`size_of_val` is not known for `fn(i32) -> i32`"
                    (compile-error "fn closure_bytes() -> usize { let twice = |x: i32| x * 2; std::mem::size_of_val(&twice) }"))
            t))
(check "... and for a struct that is #[repr(packed)]"
       (and (search "`align_of` is not known for `Tight`"
                    (compile-error "#[repr(C, packed)] struct Tight { a: u8, b: u32 }
                                    fn tight() -> usize { std::mem::align_of::<Tight>() }"))
            t))
(check "size_of of nothing in particular"
       (compile-error "fn no_bytes() -> usize { std::mem::size_of() }")
       "error: type annotations needed: `size_of` of what? Write `size_of::<T>()`")
(check "a size is a constant in the Lisp that is made"
       (let ((rust:*crate-package* (find-package :clrust-interop-test)))
         (and (search "(progn pair 16)"
                      (with-output-to-string (out)
                        (rust:expand "fn pair_bytes(pair: &(u64, u8)) -> usize { std::mem::size_of_val(pair) }"
                                     :stream out)))
              t)))

;;; ------------------------------------------------------------------
;;; Files and streams: a Rust File is a Lisp stream, and a Lisp stream is
;;; something Rust can read from and write to

(rust:rust "
use std::fs::{self, File};
use std::io::{self, BufRead, Read, Write};
use std::path::Path;

fn hail(out: &mut dyn Write, name: &str) -> io::Result<()> {
    writeln!(out, \"ahoy, {}!\", name.to_uppercase())
}

fn ruled(mut out: impl Write, width: usize) -> io::Result<usize> {
    out.write_all(\"~\".repeat(width).as_bytes())?;
    out.write(b\"\\n\")
}

fn longest_line(input: impl BufRead) -> String {
    input.lines().map(|l| l.unwrap()).max_by_key(|l| l.chars().count()).unwrap_or_default()
}

fn byte_sum(mut input: impl Read) -> u32 {
    let mut bytes = Vec::new();
    input.read_to_end(&mut bytes).unwrap();
    bytes.iter().map(|b| *b as u32).sum()
}

fn start_log(path: &Path) -> io::Result<File> {
    let mut log = File::create(path)?;
    writeln!(log, \"log opened\")?;
    Ok(log)
}

fn reopen(path: &Path) -> io::Result<File> { File::open(path) }
fn size_of_file(path: &Path) -> io::Result<u64> { Ok(fs::metadata(path)?.len()) }
fn third_byte(file: &mut File) -> u8 { let mut b = [0u8; 3]; file.read_exact(&mut b).unwrap(); b[2] }

fn announce(n: u32) {
    println!(\"by println: {}\", n);
    io::stdout().write_all(b\"by write_all\\n\").unwrap();
    let mut out = io::stdout().lock();
    writeln!(out, \"by writeln: {}\", n + 1).unwrap();
}

fn grumble() { writeln!(io::stderr(), \"a grumble\").unwrap(); eprintln!(\"and another\"); }
fn ask() -> String { let mut line = String::new(); io::stdin().read_line(&mut line).unwrap(); line.trim().to_string() }
fn lost() -> io::Error { File::open(\"/no/such/place/at.all\").unwrap_err() }

fn raw_line(mut input: impl BufRead) -> String {
    let mut line = String::new();
    let n = input.read_line(&mut line).unwrap();
    format!(\"{}:{:?}\", n, line)
}

// the two bytes of one character, in two writes
fn in_halves(out: &mut dyn Write) -> io::Result<()> {
    let bytes = \"é!\".as_bytes();
    out.write_all(&bytes[..1])?;
    out.write_all(&bytes[1..])
}

// more files than may be open at once, none of them kept
fn open_many(path: &Path, times: usize) -> io::Result<usize> {
    let mut total = 0;
    for _ in 0..times {
        let mut file = File::open(path)?;
        let mut first = [0u8; 3];
        file.read_exact(&mut first)?;
        total += first.len();
    }
    Ok(total)
}
fn kind_of(e: &io::Error) -> io::ErrorKind { e.kind() }
fn swap_in(slot: &mut File, other: File) { *slot = other; }
fn shown(file: &File) -> String { format!(\"{:?}\", file) }
fn try_read(file: &mut File) -> io::Result<usize> { let mut four = [0u8; 4]; file.read(&mut four) }
fn some_bytes(mut input: impl Read) -> io::Result<usize> { let mut eight = [0u8; 8]; input.read(&mut eight) }
fn length_of(file: &File) -> io::Result<u64> { Ok(file.metadata()?.len()) }
fn duplicate(from: &Path, to: &Path) -> io::Result<u64> { fs::copy(from, to) }

fn line_kinds(input: impl BufRead) -> Vec<String> {
    input.lines().map(|line| match line {
        Ok(text) => text,
        Err(e) => format!(\"<{:?}>\", e.kind()),
    }).collect()
}

fn open_and_read(path: &Path) -> io::Result<Vec<u8>> {
    let mut file = File::open(path)?;
    let mut four = [0u8; 4];
    let n = file.read(&mut four)?;
    Ok(four[..n].to_vec())
}

fn temp() -> String { std::env::temp_dir().display().to_string() }
")

;; Lisp streams of the test's own: one that gives a byte at a time and never
;; has another ready, and one that fails
(defclass trickle (sb-gray:fundamental-binary-input-stream)
  ((left :initarg :left :accessor trickle-left)))
(defmethod stream-element-type ((stream trickle)) '(unsigned-byte 8))
(defmethod sb-gray:stream-read-byte ((stream trickle))
  (if (trickle-left stream) (pop (trickle-left stream)) :eof))
(defmethod sb-gray:stream-listen ((stream trickle)) nil)

(define-condition soaked (stream-error) ()
  (:report (lambda (condition stream)
             (declare (ignore condition))
             (write-string "the paper is soaked through" stream))))
(defclass sodden (sb-gray:fundamental-binary-input-stream) ())
(defmethod stream-element-type ((stream sodden)) '(unsigned-byte 8))
(defmethod sb-gray:stream-read-byte ((stream sodden)) (error 'soaked :stream stream))

;; and one that ends by signalling that it has, where most just say so
(defclass abrupt (sb-gray:fundamental-binary-input-stream) ())
(defmethod stream-element-type ((stream abrupt)) '(unsigned-byte 8))
(defmethod sb-gray:stream-read-byte ((stream abrupt)) (error 'end-of-file :stream stream))

(defun write-octets-to (path &rest octets)
  (with-open-file (out path :direction :output :element-type '(unsigned-byte 8)
                            :if-exists :supersede)
    (write-sequence octets out)))

(defvar *scratch*
  (let ((dir (merge-pathnames (format nil "clrust-interop-~36R/" (random (expt 36 8) (make-random-state t)))
                              (uiop:temporary-directory))))
    (ensure-directories-exist dir)
    dir))
(defun scratch (name) (merge-pathnames name *scratch*))

(check "Rust writes to a Lisp string stream"
       (with-output-to-string (out) (hail out "bosun"))
       (format nil "ahoy, BOSUN!~%"))
(check "... and answers Ok(()) as it would to Rust"
       (let ((result (hail (make-broadcast-stream) "nobody")))
         (list (rust:ok-p result) (rust:ok-value result)))
       '(t nil))
(check "a Lisp stream handed over as an `impl Write`"
       (let (count)
         (list (with-output-to-string (out) (setf count (rust:ok-value (ruled out 5))))
               count))
       (list (format nil "~~~~~~~~~~~%") 1))
(check "text that is not ASCII goes out as the characters it is"
       (with-output-to-string (out) (hail out "søren"))
       (format nil "ahoy, SØREN!~%"))
(check "Rust reads lines from a Lisp string stream"
       (with-input-from-string (in (format nil "brig~%schooner~%yawl~%"))
         (longest-line in))
       "schooner")
(check "... and bytes, which are the UTF-8 of its characters"
       (with-input-from-string (in "aé") (byte-sum in))
       (+ 97 #xc3 #xa9))
(check "a Rust File is a Lisp stream"
       (let ((log (rust:ok-value (start-log (scratch "ship.log")))))
         (unwind-protect
              (list (streamp log) (open-stream-p log)
                    (progn (write-line "written by Lisp" log) (finish-output log) t))
           (close log)))
       '(t t t))
(check "... which Lisp and Rust both wrote to"
       (with-open-file (in (scratch "ship.log")) (list (read-line in) (read-line in)))
       '("log opened" "written by Lisp"))
(check "a Lisp pathname is a Path" (rust:ok-value (size-of-file (scratch "ship.log"))) 27)
(check "... and so is a string" (rust:ok-value (size-of-file (namestring (scratch "ship.log")))) 27)
(check "Lisp reads from a File that Rust opened"
       (let ((file (rust:ok-value (reopen (scratch "ship.log")))))
         (unwind-protect (list (read-line file) (read-char file))
           (close file)))
       '("log opened" #\w))
(check "Rust reads from a file that Lisp opened"
       (with-open-file (in (scratch "ship.log") :element-type '(unsigned-byte 8))
         (third-byte in))
       (char-code #\g))
(check "... as bytes or as characters"
       (with-open-file (in (scratch "ship.log")) (third-byte in))
       (char-code #\g))
(check "Rust writes to a file that Lisp opened"
       (progn (with-open-file (out (scratch "hail.txt") :direction :output)
                (hail out "mate"))
              (with-open-file (in (scratch "hail.txt")) (read-line in)))
       "ahoy, MATE!")
(check "what Rust prints, however it prints it, goes to *standard-output*"
       (with-output-to-string (*standard-output*) (announce 7))
       (format nil "by println: 7~%by write_all~%by writeln: 8~%"))
(check "... and what it grumbles, to *error-output*"
       (with-output-to-string (*error-output*) (grumble))
       (format nil "a grumble~%and another~%"))
(check "a line read from a stream of characters has its newline, and its length in bytes"
       (with-input-from-string (in (format nil "brig~%é~%yawl"))
         (list (raw-line in) (raw-line in) (raw-line in) (raw-line in)))
       '("5:\"brig\\n\"" "3:\"é\\n\"" "4:\"yawl\"" "0:\"\""))
(check "bytes that make up a character between them reach a stream of characters as that character"
       (with-output-to-string (out) (in-halves out))
       "é!")
(check "a File that the program has let go of is closed when the descriptors run out"
       (let ((limit (sb-alien:make-alien sb-alien:unsigned-long 2))
             (nofile #+darwin 8 #-darwin 7))
         (macrolet ((rlimit (name)
                      `(sb-alien:alien-funcall
                        (sb-alien:extern-alien ,name (function sb-alien:int sb-alien:int
                                                               (* sb-alien:unsigned-long)))
                        nofile limit)))
           (rlimit "getrlimit")
           (let ((soft (sb-alien:deref limit 0)))
             (unwind-protect
                  (progn (setf (sb-alien:deref limit 0) 48)
                         (rlimit "setrlimit")
                         (let ((result (open-many (scratch "ship.log") 400)))
                           (if (rust:ok-p result)
                               (rust:ok-value result)
                               (princ-to-string (rust:err-value result)))))
               (setf (sb-alien:deref limit 0) soft)
               (rlimit "setrlimit")
               (sb-alien:free-alien limit)))))
       1200)
(check "a File is the stream itself, so another cannot be put in its place through a `&mut`"
       (let ((one (rust:ok-value (reopen (scratch "ship.log"))))
             (other (rust:ok-value (reopen (scratch "ship.log")))))
         (unwind-protect (swap-in one other)
           (close one)
           (close other)))
       '(:signaled simple-error
         "A File cannot be replaced through a `&mut` to it: assign to the variable that holds it instead."))
(check "a Lisp stream that stands in for a File shows as the stream it is"
       (with-input-from-string (in "x")
         (let ((text (shown in)))
           (list (string= text (format nil "File { stream: ~S }" (princ-to-string in)))
                 (search "STRING-INPUT-STREAM" text))))
       '(t 18))
(check "a File that Lisp has closed fails as a bad descriptor does"
       (let ((file (rust:ok-value (reopen (scratch "ship.log")))))
         (close file)
         (let ((result (try-read file)))
           (list (rust:err-p result) (princ-to-string (rust:err-value result)))))
       '(t "Bad file descriptor (os error 9)"))
(check "a Lisp stream with no descriptor cannot say how long its file is"
       (with-input-from-string (in "x")
         (let ((result (length-of in)))
           (list (rust:err-p result) (kind-of (rust:err-value result))
                 (and (search "is a Lisp stream with no file descriptor"
                              (princ-to-string (rust:err-value result)))
                      t))))
       '(t :unsupported t))
(check "one read takes what a stream has ready, and does not wait for more"
       (let ((slow (make-instance 'trickle :left (list 104 111 121))))
         (list (rust:ok-value (some-bytes slow)) (rust:ok-value (some-bytes slow))
               (rust:ok-value (some-bytes slow)) (rust:ok-value (some-bytes slow))))
       '(1 1 1 0))
(check "... and all of what is ready, as far as there is room"
       (with-input-from-string (in "a dozen bytes") (rust:ok-value (some-bytes in)))
       8)
(check "what a Lisp stream signals comes back as an Err of its own words"
       (let ((result (some-bytes (make-instance 'sodden))))
         (list (rust:err-p result) (kind-of (rust:err-value result))
               (princ-to-string (rust:err-value result))))
       '(t :other "the paper is soaked through"))
(check "a Lisp stream that signals its end reads as cut short"
       (let ((result (some-bytes (make-instance 'abrupt))))
         (list (rust:err-p result) (kind-of (rust:err-value result))
               (princ-to-string (rust:err-value result))))
       '(t :unexpected-eof "failed to fill whole buffer"))
(check "bytes that are no text, in a Lisp stream of characters, are an Err to whoever reads them"
       (progn (write-octets-to (scratch "garbled.txt") 255 104 111 121)
              (with-open-file (in (scratch "garbled.txt") :external-format :utf-8)
                (let ((result (some-bytes in)))
                  (list (rust:err-p result) (kind-of (rust:err-value result))
                        (princ-to-string (rust:err-value result))))))
       '(t :invalid-data "stream did not contain valid UTF-8"))
(check "... and to lines() only the line they are in"
       (progn (write-octets-to (scratch "garbled.txt") 111 107 10 98 255 100 10 102 105 110 101 10)
              (with-open-file (in (scratch "garbled.txt") :external-format :utf-8)
                (line-kinds in)))
       #("ok" "<InvalidData>" "fine"))
(check "text that a Lisp stream cannot encode is an Err in Lisp's own words"
       (with-open-file (out (scratch "plain.txt") :direction :output :external-format :ascii
                                                   :if-exists :supersede)
         (let ((result (hail out "søren")))
           (list (rust:err-p result) (kind-of (rust:err-value result))
                 (and (search "cannot be encoded" (princ-to-string (rust:err-value result))) t))))
       '(t :invalid-data t))
(check "fs::copy gives the copy the permissions of the original"
       (let ((from (scratch "sealed.txt")) (to (scratch "sealed-too.txt"))
             (mask (sb-posix:umask #o077)))   ; so that making the copy does not give them by chance
         (unwind-protect
              (progn (with-open-file (out from :direction :output) (write-string "wax" out))
                     (sb-posix:chmod from #o750)
                     (list (rust:ok-value (duplicate from to))
                           (logand (sb-posix:stat-mode (sb-posix:stat to)) #o777)
                           (with-open-file (in to) (read-line in))))
           (sb-posix:umask mask)))
       (list 3 #o750 "wax"))
(check "a File on a pipe gives one read what has arrived, and does not wait for more"
       (let ((fifo (namestring (scratch "pipe"))))
         (sb-posix:mkfifo fifo #o600)
         (let ((writer (sb-posix:open fifo (logior sb-posix:o-rdwr sb-posix:o-nonblock))))
           (unwind-protect
                (progn (sb-unix:unix-write writer (coerce #(104 111 121) '(vector (unsigned-byte 8))) 0 3)
                       (handler-case (sb-ext:with-timeout 10 (rust:ok-value (open-and-read fifo)))
                         (sb-ext:timeout () :hung)))
             (sb-posix:close writer))))
       #(104 111 121))
(check "env::temp_dir is $TMPDIR when that is set, even to nothing, and else the system's choice"
       (let ((was (sb-posix:getenv "TMPDIR")))
         (unwind-protect
              (list (progn (sb-posix:setenv "TMPDIR" "/odd/place" 1) (temp))
                    (progn (sb-posix:setenv "TMPDIR" "" 1) (temp))
                    (progn (sb-posix:unsetenv "TMPDIR") (temp)))
           (if was (sb-posix:setenv "TMPDIR" was 1) (sb-posix:unsetenv "TMPDIR"))))
       (list "/odd/place" ""
             #+darwin (string-right-trim '(#\Newline)
                                         (uiop:run-program '("getconf" "DARWIN_USER_TEMP_DIR")
                                                           :output :string))
             #-darwin "/tmp"))
(check "stdin is *standard-input*"
       (with-input-from-string (*standard-input* (format nil "  aye aye  ~%more~%")) (ask))
       "aye aye")
(check "an io::Error prints as Rust displays it"
       (princ-to-string (lost))
       "No such file or directory (os error 2)")
(check "... and its kind is a keyword" (kind-of (lost)) :not-found)
(check "a failure comes back as an Err, not as a Lisp error"
       (let ((result (reopen (scratch "never-written.txt"))))
         (list (rust:err-p result) (kind-of (rust:err-value result))))
       '(t :not-found))
(check "Read and Write can be implemented for a struct, but not for an enum"
       (compile-error "use std::io::{self, Write};
                       enum Valve { Open, Shut }
                       impl Write for Valve {
                           fn write(&mut self, buf: &[u8]) -> io::Result<usize> { Ok(buf.len()) }
                           fn flush(&mut self) -> io::Result<()> { Ok(()) }
                       }")
       "error: `Write` can only be implemented for a struct here, not for `Valve`")
(check "... and BufRead not at all"
       (compile-error "use std::io::{self, BufRead, Read};
                       struct Tap;
                       impl Read for Tap { fn read(&mut self, _buf: &mut [u8]) -> io::Result<usize> { Ok(0) } }
                       impl BufRead for Tap {
                           fn fill_buf(&mut self) -> io::Result<&[u8]> { Ok(&[]) }
                           fn consume(&mut self, _amount: usize) {}
                       }")
       "error: `BufRead` cannot be implemented here: implement `Read`, and wrap the reader in a `BufReader`")
(uiop:delete-directory-tree *scratch* :validate (lambda (dir) (search "clrust-interop-" (namestring dir))))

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
(check "an unknown name, with rustc's code for it" (compile-error "fn f() -> i32 { nope }")
       "error[E0425]: cannot find value `nope` in this scope")
(check "mutating without mut"
       (and (search "not declared as mutable" (compile-error "let v = vec![1]; v.push(2);")) t))
(check "a failed compile defines nothing"
       (progn (compile-error "fn half_baked() -> i32 { 1 }  fn other() -> i32 { nope }")
              (fboundp 'half-baked))
       nil)
;;; ------------------------------------------------------------------
;;; A HashMap is a Lisp hash table

(rust:rust "
use std::collections::{HashMap, HashSet};

fn stores() -> HashMap<String, u32> {
    let mut held = HashMap::new();
    held.insert(String::from(\"rope\"), 40);
    held.insert(String::from(\"tar\"), 3);
    held
}

fn restock(held: &mut HashMap<String, u32>, what: &str, more: u32) -> u32 {
    let n = held.entry(what.to_string()).or_insert(0);
    *n += more;
    *n
}

fn plenty(held: &HashMap<String, u32>) -> Vec<String> {
    let mut names: Vec<String> = held.iter().filter(|(_, n)| **n >= 10).map(|(name, _)| name.clone()).collect();
    names.sort();
    names
}

fn initials(names: &[&str]) -> HashSet<char> {
    names.iter().filter_map(|name| name.chars().next()).collect()
}

fn begins(seen: &HashSet<char>, with: char) -> bool { seen.contains(&with) }

#[derive(Debug, Clone, PartialEq, Eq, Hash)]
struct Berth { quay: char, number: u8 }

fn moored() -> HashMap<Berth, String> {
    HashMap::from([(Berth { quay: 'e', number: 2 }, String::from(\"Curlew\"))])
}
")

(check "a HashMap comes back as a hash table, which GETHASH reads with a Lisp string"
       (let ((held (stores)))
         (list (hash-table-p held) (hash-table-count held)
               (gethash "rope" held) (gethash "tar" held) (gethash "oakum" held)))
       '(t 2 40 3 nil))
(check "MAPHASH walks one"
       (let ((total 0))
         (maphash (lambda (name n) (declare (ignore name)) (incf total n)) (stores))
         total)
       43)
(check "Lisp makes one for Rust to change"
       (let ((held (rust:make-hash-map)))
         (setf (gethash "tar" held) 5)
         (list (restock held "tar" 2) (restock held "pitch" 30)
               (gethash "tar" held) (gethash "pitch" held) (plenty held)))
       '(7 30 7 30 #("pitch")))
(check "an EQUAL hash table will do, where the keys are strings"
       (let ((held (make-hash-table :test 'equal)))
         (setf (gethash "tar" held) 5 (gethash "rope" held) 12)
         (list (restock held "tar" 20) (hash-table-count held) (plenty held)))
       '(25 2 #("rope" "tar")))
(check "a key that is a struct is found by a struct like it"
       (list (gethash (make-berth :quay #\e :number 2) (moored))
             (gethash (make-berth :quay #\e :number 3) (moored)))
       '("Curlew" nil))
(check "a HashSet holds each element under itself"
       (let ((seen (initials (vector "brig" "yawl" "barque"))))
         (list (hash-table-count seen) (gethash #\b seen) (gethash #\k seen)
               (begins seen #\y) (begins seen #\k)))
       '(2 #\b nil t nil))
(check "what is not a hash table is not a HashMap"
       (handler-case (restock (list "tar" 5) "tar" 1)
         (type-error () :type-error))
       :type-error)
(check "or_default wants a Default"
       (compile-error "use std::collections::HashMap;
struct Hull { length: u32 }
fn main() {
    let mut yard: HashMap<u8, Hull> = HashMap::new();
    yard.entry(1).or_default();
}")
       "error: `.or_default()` needs a value type with a `Default`, and `Hull` has none")
(check "a hash by hand is refused, in so many words"
       (compile-error "use std::hash::{Hash, Hasher};
struct Tag(String);
impl Hash for Tag {
    fn hash<H: Hasher>(&self, state: &mut H) { self.0.len().hash(state); }
}")
       "error: `impl Hash` by hand is not supported: write `#[derive(Hash)]`, which hashes every field")

;;; ------------------------------------------------------------------
;;; An Rc counts its owners, and Lisp can be one of them

(defun bail (depth) (throw 'surface depth))

(rust:rust "
use std::cell::RefCell;
use std::collections::{HashMap, HashSet};
use std::rc::{Rc, Weak};

struct Buoy { name: String }

impl Drop for Buoy {
    fn drop(&mut self) { println!(\"{} cut loose\", self.name); }
}

fn moor(name: &str) -> Buoy { Buoy { name: name.to_string() } }
fn sink(buoy: Buoy) -> usize { buoy.name.len() }
fn sight(buoy: &Buoy) -> usize { buoy.name.len() }

fn chart() -> Rc<String> { Rc::new(String::from(\"soundings\")) }
fn copy_of(chart: &Rc<String>) -> Rc<String> { Rc::clone(chart) }
fn holders(chart: &Rc<String>) -> usize { Rc::strong_count(chart) }
fn stow(chart: Rc<String>) -> usize { chart.len() }

fn tally() -> Rc<RefCell<Vec<u32>>> { Rc::new(RefCell::new(vec![1, 2])) }
fn in_all(tally: &Rc<RefCell<Vec<u32>>>) -> u32 { tally.borrow().iter().sum() }

extern \"Lisp\" { fn bail(depth: u32) -> u32; }
fn dive(depth: u32) -> u32 {
    let _marker = moor(\"the marker\");
    bail(depth) + 1
}

fn lookout(name: &str) -> impl Fn() -> usize {
    let buoy = moor(name);
    move || sight(&buoy)
}

struct Fast<'a> { to: &'a Buoy, chart: Rc<String> }
fn made_fast<'a>(to: &'a Buoy, chart: &Rc<String>) -> Fast<'a> { Fast { to, chart: Rc::clone(chart) } }

fn both_ways(chart: &Rc<String>) -> HashMap<Rc<String>, Rc<String>> {
    HashMap::from([(Rc::clone(chart), Rc::clone(chart))])
}
fn second_set(charts: &HashSet<Rc<String>>) -> HashSet<Rc<String>> { charts.clone() }

fn copies(chart: &Rc<String>, n: usize) -> Vec<Rc<String>> { (0..n).map(|_| Rc::clone(chart)).collect() }
fn perhaps(chart: &Rc<String>) -> Option<Rc<String>> { Some(Rc::clone(chart)) }
fn surely(chart: &Rc<String>, good: bool) -> Result<Rc<String>, Rc<String>> {
    if good { Ok(Rc::clone(chart)) } else { Err(Rc::clone(chart)) }
}
fn celled(chart: &Rc<String>) -> RefCell<Rc<String>> { RefCell::new(Rc::clone(chart)) }
fn paired(chart: &Rc<String>) -> (Rc<String>, u8) { (Rc::clone(chart), 1) }
fn watcher(chart: &Rc<String>) -> Weak<String> { Rc::downgrade(chart) }
fn watchers(chart: &Rc<String>) -> usize { Rc::weak_count(chart) }

type Pins = HashSet<(&'static str, Rc<String>)>;
fn pinned(chart: &Rc<String>) -> Pins { HashSet::from([(\"here\", Rc::clone(chart))]) }
fn pinned_again(pins: &Pins) -> Pins { pins.clone() }

trait Marked { fn marks(&self) -> usize; }
impl Marked for Vec<Rc<String>> { fn marks(&self) -> usize { self.len() } }
fn marked(chart: &Rc<String>) -> Box<dyn Marked> { Box::new(copies(chart, 2)) }
fn seen_as(charts: &Vec<Rc<String>>) -> &dyn Marked { charts }
fn marks_on(what: &dyn Marked) -> usize { what.marks() }
")

(check "an Rc comes back as one cell, however many own it"
       (let* ((mine (chart)) (yours (copy-of mine)))
         (list (eq mine yours) (rust:rc-value mine) (rust:rc-strong-count mine) (holders mine)))
       '(t "soundings" 2 2))
(check "DROP-VALUE is how Lisp says it is done with one"
       (let* ((mine (chart)) (yours (copy-of mine)))
         (rust:drop-value yours)
         (list (holders mine) (progn (rust:drop-value mine) (rust:rc-strong-count mine))))
       '(1 0))
(check "a Rust function that takes an Rc by value takes Lisp's share of it"
       (let ((mine (chart)))
         (list (stow (copy-of mine)) (holders mine) (stow mine) (rust:rc-strong-count mine)))
       '(9 1 9 0))
(check "Lisp makes one for Rust"
       (let ((mine (rust:make-rc "lead line")))
         (list (holders mine) (stow (copy-of mine)) (holders mine)))
       '(1 9 1))
(check "a RefCell is a box that Lisp can reach into"
       (let ((mine (tally)))
         (vector-push-extend 4 (rust:ref-cell-value (rust:rc-value mine)))
         (in-all mine))
       7)
(check "and one that Lisp can make"
       (in-all (rust:make-rc (rust:make-ref-cell (vector 5 6))))
       11)
(check "a Rust function that takes a value with a Drop drops it"
       (with-output-to-string (*standard-output*) (sink (moor "red")))
       (format nil "red cut loose~%"))
(check "one that borrows it does not, and nor does Lisp until it says so"
       (let ((buoy (moor "green")))
         (list (with-output-to-string (*standard-output*) (sight buoy))
               (with-output-to-string (*standard-output*) (rust:drop-value buoy))))
       (list "" (format nil "green cut loose~%")))
(check "a THROW through a Rust function drops what the function owned"
       (let (depth)
         (list (with-output-to-string (*standard-output*)
                 (setf depth (catch 'surface (dive 3))))
               depth))
       (list (format nil "the marker cut loose~%") 3))
(check "a closure that owns something is dropped the same way"
       (let ((watch (lookout "amber")))
         (list (funcall watch)
               (with-output-to-string (*standard-output*) (rust:drop-value watch))
               (with-output-to-string (*standard-output*) (rust:drop-value watch))))
       (list 5 (format nil "amber cut loose~%") ""))
(check "a struct drops what is its own, and not what it was lent"
       (let* ((buoy (moor "white")) (mine (chart)) (fast (made-fast buoy mine)))
         (list (holders mine)
               (with-output-to-string (*standard-output*) (rust:drop-value fast))
               (holders mine)
               (with-output-to-string (*standard-output*) (rust:drop-value buoy))))
       (list 2 "" 1 (format nil "white cut loose~%")))
(check "a map that holds one Rc as a key and as its value owns it twice"
       (let* ((mine (chart)) (map (both-ways mine)))
         (list (rust:rc-strong-count mine)
               (progn (rust:drop-value map) (rust:rc-strong-count mine))))
       '(3 1))
(check "a set that Lisp makes owns each element once, and so does a clone of it"
       (let ((mine (chart)) (set (rust:make-hash-set)))
         (setf (gethash mine set) mine)  ; the set has Lisp's share of it now
         (let ((copy (second-set set)))
           (list (rust:rc-strong-count mine)
                 (progn (rust:drop-value copy) (rust:rc-strong-count mine))
                 (progn (rust:drop-value set) (rust:rc-strong-count mine)))))
       '(2 1 0))
(check "Lisp drops whatever Rust gave it, going by what it finds there"
       (let ((mine (chart)))
         (flet ((held-and-dropped (value)
                  (list (holders mine) (progn (rust:drop-value value) (holders mine)))))
           (list (held-and-dropped (copies mine 3))
                 (held-and-dropped (perhaps mine))
                 (held-and-dropped (surely mine t))
                 (held-and-dropped (surely mine nil))
                 (held-and-dropped (celled mine))
                 (held-and-dropped (paired mine)))))
       '((4 1) (2 1) (2 1) (2 1) (2 1) (2 1)))
(check "a Weak that Lisp drops is one watcher fewer"
       (let* ((mine (chart)) (weak (watcher mine)))
         (list (watchers mine) (progn (rust:drop-value weak) (watchers mine))))
       '(1 0))
(check "a clone that Rust makes of a set of pairs is a set, as Lisp finds when it drops it"
       (let* ((mine (chart)) (pins (pinned mine)) (more (pinned-again pins)))
         (list (holders mine)
               (progn (rust:drop-value more) (holders mine))
               (progn (rust:drop-value pins) (holders mine))))
       '(3 2 1))
(check "a boxed trait object that Lisp is given owns what is in the box"
       (let* ((mine (chart)) (box (marked mine)))
         (list (holders mine) (marks-on box) (progn (rust:drop-value box) (holders mine))))
       '(3 2 1))
(check "a trait object that Lisp is lent owns nothing"
       (let* ((mine (chart)) (charts (copies mine 2)) (view (seen-as charts)))
         (list (marks-on view)
               (progn (rust:drop-value view) (holders mine))
               (progn (rust:drop-value charts) (holders mine))))
       '(2 3 1))
(check "a reference to an Rc is no trait object of what the Rc holds"
       (compile-error "use std::rc::Rc;
trait Lit { fn lit(&self) -> bool; }
struct Wick;
impl Lit for Wick { fn lit(&self) -> bool { true } }
fn ask(what: &dyn Lit) -> bool { what.lit() }
fn asked() -> bool { let wick = Rc::new(Wick); ask(&wick) }")
       "error: the trait bound `Rc<Wick>: Lit` is not satisfied")
(check "a crate with no Rc and no Drop has no Lisp for dropping, whatever its functions are given"
       (let* ((rust:*crate-package* (make-package "CLRUST-INTEROP-PLAIN" :use '()))
              (lisp (with-output-to-string (out)
                      (rust:expand "fn tallied(what: impl std::fmt::Display, by: impl Fn(u32) -> u32, kept: Box<dyn std::fmt::Debug>) -> String {
    format!(\"{} {} {:?}\", what, by(2), kept)
}
fn lent(step: u32) -> String {
    let stepped = move |n: u32| n + step;
    tallied(step, &stepped, Box::new(step))
}"
                                   :stream out))))
         (list (and (search "(defun tallied (what by kept)" lisp) t)
               (and (search "(tallied " lisp) t)
               (search "unwind-protect" lisp)
               (search "drop" lisp)
               (search "moved" lisp)
               (search "owns" lisp)))
       '(t t nil nil nil nil))
(check "a Drop for an enum with a bare variant is refused"
       (compile-error "enum Tide { High(u8), Slack }
impl Drop for Tide { fn drop(&mut self) {} }")
       "error: `impl Drop` for an enum with a variant that has no fields is not supported: such a variant is a Lisp keyword, which does not know what enum it belongs to")

(check "Rust that begins part way down a file is refused by the lines of the file, and so is what is said under the error"
       (handler-case
           (progn (rust:eval "fn stow(_chart: String) {}
fn stowed_twice() {
    let chart = String::from(\"soundings\");
    stow(chart);
    stow(chart);
}"
                             :package :clrust-interop-test :line 40)
                  :compiled)
         (rust:rust-compile-error (e)
           (let ((text (princ-to-string e)))
             (list (subseq text 0 (position #\Newline text))
                   ;; the lines in the margin, from the top
                   (with-input-from-string (in text)
                     (loop for line = (read-line in nil)
                           while line
                           for n = (parse-integer line :junk-allowed t)
                           when (and n (search " | " line)) collect n))))))
       '("error[E0382]: use of moved value: `chart`" (44 43)))

;;; ------------------------------------------------------------------
;;; A RefCell counts its borrows, and a borrow too many is a condition

(rust:rust "
use std::cell::{Ref, RefCell};

fn ledger() -> RefCell<Vec<u32>> { RefCell::new(vec![4, 9]) }
fn page(ledger: &RefCell<Vec<u32>>) -> Ref<'_, Vec<u32>> { ledger.borrow() }
fn entries(page: &Ref<'_, Vec<u32>>) -> usize { page.len() }
fn free(ledger: &RefCell<Vec<u32>>) -> bool { ledger.try_borrow_mut().is_ok() }
fn readable(ledger: &RefCell<Vec<u32>>) -> bool { ledger.try_borrow().is_ok() }

fn struck(ledger: &RefCell<Vec<u32>>) -> usize {
    let page = ledger.borrow();
    ledger.replace(Vec::new());
    page.len()
}
fn emptied(ledger: &RefCell<Vec<u32>>) -> usize {
    let page = ledger.borrow();
    ledger.take();
    page.len()
}
fn exchanged(ledger: &RefCell<Vec<u32>>, other: &RefCell<Vec<u32>>) -> usize {
    let page = ledger.borrow();
    other.swap(ledger);
    page.len()
}
fn exchanged_with_itself(ledger: &RefCell<Vec<u32>>) { ledger.swap(ledger) }
fn copied_while_written(ledger: &RefCell<Vec<u32>>) -> usize {
    let mut page = ledger.borrow_mut();
    page.push(1);
    ledger.clone().into_inner().len()
}
fn compared_while_written(ledger: &RefCell<Vec<u32>>, other: &RefCell<Vec<u32>>) -> bool {
    let mut page = ledger.borrow_mut();
    page.push(1);
    other == ledger
}
fn ordered_while_written(ledger: &RefCell<Vec<u32>>, other: &RefCell<Vec<u32>>) -> bool {
    let mut page = ledger.borrow_mut();
    page.push(1);
    ledger < other
}
fn written_twice(ledger: &RefCell<Vec<u32>>) -> usize {
    let mut page = ledger.borrow_mut();
    page.push(1);
    ledger.borrow_mut().len()
}
fn struck_while_written(ledger: &RefCell<Vec<u32>>) -> usize {
    let mut page = ledger.borrow_mut();
    page.push(1);
    ledger.replace(Vec::new()).len()
}
fn exchanged_from(ledger: &RefCell<Vec<u32>>, other: &RefCell<Vec<u32>>) -> usize {
    let page = ledger.borrow();
    ledger.swap(other);
    page.len()
}
fn compared_from(ledger: &RefCell<Vec<u32>>, other: &RefCell<Vec<u32>>) -> bool {
    let mut page = ledger.borrow_mut();
    page.push(1);
    ledger == other
}
fn ordered_from(ledger: &RefCell<Vec<u32>>, other: &RefCell<Vec<u32>>) -> bool {
    let mut page = ledger.borrow_mut();
    page.push(1);
    other < ledger
}
fn copied_in_a_row(ledgers: &Vec<RefCell<Vec<u32>>>) -> usize {
    let mut page = ledgers[0].borrow_mut();
    page.push(1);
    ledgers.clone().len()
}
fn label_copied_while_written(slot: &RefCell<&'static str>) -> usize {
    let _held = slot.borrow_mut();
    slot.clone().into_inner().len()
}
fn label_copied(slot: &RefCell<&'static str>) -> usize {
    slot.clone().into_inner().len()
}
fn all_three_while_read(ledger: &RefCell<Vec<u32>>, other: &RefCell<Vec<u32>>) -> (usize, bool, bool) {
    let page = ledger.borrow();
    (ledger.clone().into_inner().len() + page.len(), ledger == other, ledger < other)
}
")

(check "a RefCell that is being written is not lent out to be written again"
       (let ((mine (ledger)))
         (list (panic-message (written-twice mine)) (free mine) (rust:ref-cell-value mine)))
       (list "RefCell already borrowed" t (vector 4 9 1)))
(check "and that panic is not one to carry on from: there is no borrow to carry on with"
       (let ((mine (ledger)))
         (handler-case
             (handler-bind ((rust:rust-panic
                              (lambda (p)
                                (let ((on (or (find-restart 'continue p) (find-restart 'use-value p))))
                                  (when on (invoke-restart on))))))
               (written-twice mine))
           (rust:rust-panic () :no-way-on)))
       :no-way-on)
(check "a RefCell that is being read is not replaced, and the panic gives back what was borrowed"
       (let ((mine (ledger)))
         (list (panic-message (struck mine)) (free mine) (rust:ref-cell-value mine)))
       (list "RefCell already borrowed" t (vector 4 9)))
(check "nor is one that is being written"
       (let ((mine (ledger)))
         (list (panic-message (struck-while-written mine)) (free mine)))
       '("RefCell already borrowed" t))
(check "nor taken"
       (let ((mine (ledger)))
         (list (panic-message (emptied mine)) (free mine)))
       '("RefCell already borrowed" t))
(check "nor swapped with another, whichever of the two is asked"
       (let ((mine (ledger)) (yours (ledger)))
         (list (panic-message (exchanged mine yours)) (panic-message (exchanged-from mine yours))
               (free mine) (free yours)))
       '("RefCell already borrowed" "RefCell already borrowed" t t))
(check "nor with itself"
       (let ((mine (ledger)))
         (list (panic-message (exchanged-with-itself mine)) (free mine)))
       '("RefCell already borrowed" t))
(check "one that is being written is not cloned"
       (let ((mine (ledger)))
         (list (panic-message (copied-while-written mine)) (free mine)))
       '("RefCell already mutably borrowed" t))
(check "nor cloned as one of several"
       (let ((mine (ledger)))
         (list (panic-message (copied-in-a-row (vector mine (ledger)))) (free mine)))
       '("RefCell already mutably borrowed" t))
(check "nor one whose clone goes by its type, for what it holds is a reference"
       (let ((mine (rust:make-ref-cell "north")))
         (list (label-copied mine) (panic-message (label-copied-while-written mine)) (free mine)))
       '(5 "RefCell already mutably borrowed" t))
(check "nor compared from either side"
       (let ((mine (ledger)) (yours (ledger)))
         (list (panic-message (compared-from mine yours))
               (panic-message (ordered-from mine yours))
               (free mine)))
       '("RefCell already mutably borrowed" "RefCell already mutably borrowed" t))
(check "nor compared"
       (let ((mine (ledger)) (yours (ledger)))
         (list (panic-message (compared-while-written mine yours))
               (panic-message (ordered-while-written mine yours))
               (free mine)))
       '("RefCell already mutably borrowed" "RefCell already mutably borrowed" t))
(check "one that is being read is all three"
       (let ((mine (ledger)))
         (list (all-three-while-read mine (ledger)) (free mine)))
       (list (vector 4 t nil) t))
(check "a guard that Rust hands to Lisp is a borrow until Lisp drops it"
       (let* ((mine (ledger)) (held (page mine)))
         (list (entries held) (free mine) (readable mine)
               (progn (rust:drop-value held) (free mine))))
       '(2 nil t t))

(check "a line given to rust:eval lets go of what it borrowed on the way to its value"
       (progn (rust:eval "use std::cell::RefCell; let till = RefCell::new(vec![7u32, 2]);"
                         :package :clrust-interop-test)
              (list (rust:eval "till.borrow().len()" :package :clrust-interop-test)
                    (rust:eval "till.borrow_mut().push(5)" :package :clrust-interop-test)
                    (rust:eval "till.try_borrow_mut().is_ok()" :package :clrust-interop-test)))
       '(2 nil t))
(check "a borrow that was refused is an Err, and Lisp can tell which"
       (let ((held (rust:eval "till.borrow_mut()" :package :clrust-interop-test)))
         (prog1 (list (rust:eval "till.try_borrow()" :package :clrust-interop-test)
                      (rust:eval "till.try_borrow_mut()" :package :clrust-interop-test))
           (rust:drop-value held)))
       (list (rust:err :borrow-error) (rust:err :borrow-mut-error)))
(check "but a guard that is its value is the caller's, and a borrow until Lisp drops it"
       (let ((held (rust:eval "till.borrow_mut()" :package :clrust-interop-test)))
         (list (rust:eval "till.try_borrow().is_ok()" :package :clrust-interop-test)
               (progn (rust:drop-value held)
                      (rust:eval "till.try_borrow().is_ok()" :package :clrust-interop-test))
               (rust:eval "till.borrow().len()" :package :clrust-interop-test)))
       '(nil t 3))

;; a crate with no Rc and no `impl Drop` drops nothing, until it has a guard
(defpackage :clrust-interop-guards (:use :cl))
(check "a guard that a closure took is given back when the closure is dropped"
       (progn (rust:eval "use std::cell::RefCell;
fn peeked(cell: &RefCell<Vec<u32>>) -> (usize, bool) {
    let seen = {
        let held = cell.borrow();
        let later = move || held.len();
        later()
    };
    (seen, cell.try_borrow_mut().is_ok())
}" :package :clrust-interop-guards)
              (funcall (intern "PEEKED" :clrust-interop-guards) (rust:make-ref-cell (vector 6 1))))
       (vector 2 t))
(defpackage :clrust-interop-held (:use :cl))
(check "and a struct that may hold one knows to drop it, before anything has borrowed"
       (progn (rust:eval "use std::cell::{Ref, RefCell};
struct Reader<'a> { page: Ref<'a, Vec<u32>>, at: usize }
impl<'a> Reader<'a> { fn next(&mut self) -> Option<u32> { self.at += 1; self.page.get(self.at - 1).copied() } }"
                         :package :clrust-interop-held)
              (rust:eval "fn reader(cell: &RefCell<Vec<u32>>) -> Reader<'_> { Reader { page: cell.borrow(), at: 0 } }
fn unread(cell: &RefCell<Vec<u32>>) -> bool { cell.try_borrow_mut().is_ok() }
fn first_read(cell: &RefCell<Vec<u32>>) -> (Option<u32>, bool, bool) {
    let first = {
        let mut reader = reader(cell);
        (reader.next(), unread(cell))
    };
    (first.0, first.1, unread(cell))
}" :package :clrust-interop-held)
              (flet ((call (name &rest arguments)
                       (apply (intern name :clrust-interop-held) arguments)))
                (let* ((cell (rust:make-ref-cell (vector 6 1)))
                       (held (call "READER" cell)))
                  ;; Lisp drops a struct with nothing to go by but the struct
                  (list (call "UNREAD" cell)
                        (progn (rust:drop-value held) (call "UNREAD" cell))
                        (call "FIRST-READ" cell)))))
       (list nil t (vector (rust:some 6) nil t)))

(defpackage :clrust-interop-lent (:use :cl))
(check "nor to drop what it was only lent, though that is a guard too"
       (progn (rust:eval "use std::cell::{Ref, RefCell};
struct Glance<'a> { own: Ref<'a, Vec<u32>>, lent: &'a Ref<'a, Vec<u32>> }"
                         :package :clrust-interop-lent)
              (rust:eval "fn glanced(cell: &RefCell<Vec<u32>>) -> (usize, bool, bool) {
    let held = cell.borrow();
    let seen = {
        let glance = Glance { own: cell.borrow(), lent: &held };
        glance.own.len() + glance.lent.len()
    };
    let still = cell.try_borrow_mut().is_err();
    drop(held);
    (seen, still, cell.try_borrow_mut().is_ok())
}" :package :clrust-interop-lent)
              (funcall (intern "GLANCED" :clrust-interop-lent) (rust:make-ref-cell (vector 6 1))))
       (vector 4 t t))

(check "what a Ref has borrowed is there to be read, and is not changed through it"
       (compile-error "use std::cell::RefCell;
fn misread(ledger: &RefCell<Vec<u32>>) { let mut page = ledger.borrow(); page.push(1); }")
       "error: cannot call `.push()`, which needs `&mut self`: it is behind a `&` reference")
(check "nor lent on to be changed"
       (compile-error "use std::cell::RefCell;
fn doubled(entries: &mut Vec<u32>) { entries.push(0); }
fn misread(ledger: &RefCell<Vec<u32>>) { let mut page = ledger.borrow(); doubled(&mut page); }")
       "error: mismatched types: expected `&mut Vec<u32>`, found `&mut Ref<'_, Vec<u32>>`")
(check "a RefMut changes what it has borrowed where the RefMut itself may be changed"
       (compile-error "use std::cell::RefCell;
fn miswritten(ledger: &RefCell<Vec<u32>>) { let page = ledger.borrow_mut(); page.push(1); }")
       "error: cannot call `.push()`, which needs `&mut self`: `page` is not declared as mutable (write `let mut page`)")
(check "and a RefCell is asked for a `&mut` to what it holds where the RefCell may be changed"
       (compile-error "use std::cell::RefCell;
fn miskept(ledger: RefCell<Vec<u32>>) -> usize { ledger.get_mut().len() }")
       "error: cannot call `.get_mut()`, which needs `&mut self`: `ledger` is not declared as mutable (write `let mut ledger`)")

(check "what a `&` points at is not given a new value"
       (compile-error "fn reset(level: &u32) { *level = 4; }")
       "error: cannot assign to this: it is behind a `&` reference")
(check "a RefMut that may not be changed is not given a new value to hold"
       (compile-error "use std::cell::RefCell;
fn reset(ledger: &RefCell<Vec<u32>>) { let page = ledger.borrow_mut(); *page = Vec::new(); }")
       "error: cannot assign to this: `page` is not declared as mutable (write `let mut page`)")
(check "nor is a Ref, whatever may be done to it"
       (compile-error "use std::cell::RefCell;
fn reset(ledger: &RefCell<Vec<u32>>) { let mut page = ledger.borrow(); *page = Vec::new(); }")
       "error: cannot assign to this: it is behind a `&` reference")
(check "nor a Box that may not be changed"
       (compile-error "fn refill(crate_of: Box<u32>) { *crate_of = 4; }")
       "error: cannot assign to this: `crate_of` is not declared as mutable (write `let mut crate_of`)")
(check "what an Rc points at is not given a new value, but where a `&mut`, a Box or a RefMut points, an Rc is"
       (list (compile-error "use std::rc::Rc;
fn reset(mut shared: Rc<Vec<u32>>) { *shared = Vec::new(); }")
             (compile-error "use std::rc::Rc; use std::cell::RefCell;
fn veered(slot: &mut Rc<u32>, crate_of: &mut Box<Rc<u32>>, cell: &RefCell<Rc<u32>>, to: &Rc<u32>) {
    *slot = Rc::clone(to); **crate_of = Rc::clone(to); *cell.borrow_mut() = Rc::clone(to); }"))
       '("error: cannot assign to this: it is behind a `&` reference" :compiled))

;;; ------------------------------------------------------------------
;;; A Duration is a number of nanoseconds, and the environment is Lisp's own

(rust:rust "
use std::env;
use std::time::{Duration, Instant};

fn lingered(pause: Duration) -> Duration { pause * 2 }
fn quarter() -> Duration { Duration::from_millis(250) }
fn longest(pauses: &[Duration]) -> Option<Duration> { pauses.iter().copied().max() }
fn cast_off() -> Instant { Instant::now() }
fn under_way(since: Instant) -> Duration { since.elapsed() }
fn later(start: Instant, by: Duration) -> Instant { start + by }
fn begun(at: Instant) -> bool { at <= Instant::now() }
fn from_the_back() -> Option<u32> {
    let mut ones = std::iter::from_fn(|| Some(1u32));
    ones.next_back()
}

fn berth() -> Result<String, env::VarError> { env::var(\"CLRUST_INTEROP_BERTH\") }
fn make_fast(at: &str) { env::set_var(\"CLRUST_INTEROP_BERTH\", at) }
fn slip() { env::remove_var(\"CLRUST_INTEROP_BERTH\") }
")

(check "a Duration is an integer of nanoseconds, in and out"
       (list (lingered 1500000000) (quarter) (longest (vector 5 900 40)) (longest (vector)))
       (list 3000000000 250000000 (rust:some 900) :none))
(check "and only that: a negative number or a float is a type error at the call"
       (flet ((refused (pause) (handler-case (lingered pause) (type-error () :type-error))))
         (list (refused -1) (refused 1.5d0) (refused "soon")))
       '(:type-error :type-error :type-error))
(check "an Instant is an integer too: nanoseconds on the monotonic clock"
       (let ((start (cast-off)))
         (list (integerp start) (<= start (cast-off))
               (typep (under-way start) '(integer 0))
               (- (later start 2000) start)
               (begun start)
               (handler-case (begun 0.5) (type-error () :type-error))))
       '(t t t 2000 t :type-error))
(check "env::var reads the environment of the Lisp process"
       (progn (sb-posix:setenv "CLRUST_INTEROP_BERTH" "east quay" 1)
              (prog1 (berth) (sb-posix:unsetenv "CLRUST_INTEROP_BERTH")))
       (rust:ok "east quay"))
(check "a variable that is not there is the keyword :NOT-PRESENT"
       (berth)
       (rust:err :not-present))
(check "one that is not text is a NotUnicode around what could be read of it, and PRINC shows what {} does"
       (progn (sb-alien:alien-funcall
               (sb-alien:extern-alien "setenv" (function sb-alien:int
                                                         (sb-alien:c-string :external-format :latin-1)
                                                         (sb-alien:c-string :external-format :latin-1)
                                                         sb-alien:int))
               "CLRUST_INTEROP_BERTH" (coerce (list #\q (code-char #xFF) #\y) 'string) 1)
              (let ((found (berth)))
                (sb-posix:unsetenv "CLRUST_INTEROP_BERTH")
                (list (rust:err-p found)
                      (princ-to-string (rust:err-value found))
                      (prin1-to-string (rust:err-value found)))))
       (list t
             (format nil "environment variable was not valid unicode: \"q~Ay\"" (code-char #xFFFD))
             (format nil "#<NotUnicode(\"q~Ay\")>" (code-char #xFFFD))))
(check "what Rust sets and removes, Lisp sees set and removed"
       (list (progn (make-fast "west quay") (sb-ext:posix-getenv "CLRUST_INTEROP_BERTH"))
             (progn (slip) (sb-ext:posix-getenv "CLRUST_INTEROP_BERTH")))
       '("west quay" nil))

(check "a range of what has no order cannot be asked what it contains"
       (compile-error "struct Unranked(u8);
fn between(low: Unranked, high: Unranked, it: Unranked) -> bool { (low..high).contains(&it) }")
       "error: binary operation `<` cannot be applied to type `Unranked`")
(check "next_back on an iterator that only goes forwards is a panic: rustc would not have compiled it"
       (panic-message (from-the-back))
       "this iterator cannot be taken from the back (it is not double-ended)")

;;; ------------------------------------------------------------------
;;; A thread is a Lisp thread

(rust:rust "
use std::io::{self, Write};
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::mpsc::{self, Receiver, Sender};
use std::sync::{Arc, Mutex, MutexGuard, RwLock};
use std::thread::{self, JoinHandle};

static HAILS: AtomicUsize = AtomicUsize::new(0);
static WATCH_LOG: Mutex<Vec<u32>> = Mutex::new(Vec::new());

fn pipe_up(from: u32) -> usize {
    WATCH_LOG.lock().unwrap().push(from);
    HAILS.fetch_add(1, Ordering::SeqCst) + 1
}
fn hails() -> usize { HAILS.load(Ordering::SeqCst) }
fn watch_log() -> Vec<u32> {
    let mut all = WATCH_LOG.lock().unwrap().clone();
    all.sort();
    all
}

fn send_ashore(errand: fn() -> i64) -> JoinHandle<i64> { thread::spawn(errand) }
fn back_aboard(hand: JoinHandle<i64>) -> Result<i64, String> {
    hand.join().map_err(|_| String::from(\"lost ashore\"))
}
fn overboard() -> bool {
    thread::spawn(|| -> u8 { panic!(\"the mast is down\") }).join().is_err()
}

fn signal_halyard() -> (Sender<u8>, Receiver<u8>) { mpsc::channel() }
fn masthead(name: &str, flags: Receiver<u8>) -> JoinHandle<u8> {
    thread::Builder::new().name(name.to_string()).spawn(move || flags.recv().unwrap()).unwrap()
}
fn hoist(halyard: &Sender<u8>, flag: u8) { halyard.send(flag).unwrap(); }
fn seen(watcher: JoinHandle<u8>) -> u8 { watcher.join().unwrap() }

fn ships_bell(rung: i64) -> Arc<Mutex<i64>> { Arc::new(Mutex::new(rung)) }
fn ring(bell: &Arc<Mutex<i64>>) -> i64 {
    let mut rung = bell.lock().unwrap();
    *rung += 1;
    *rung
}

fn muster(hands: u32) {
    let mut crew = Vec::new();
    for n in 0..hands {
        crew.push(thread::spawn(move || println!(\"hand {n} aboard\")));
    }
    for hand in crew {
        hand.join().unwrap();
    }
    println!(\"all aboard\");
}

fn who_goes_there() -> (Option<String>, String) {
    let me = thread::current();
    (me.name().map(|name| name.to_string()), format!(\"{:?}\", me.id()))
}
fn asleep_until_called() -> u8 {
    thread::park();
    1
}
fn myself() -> thread::Thread { thread::current() }
fn rouse(sleeper: &thread::Thread) { sleeper.unpark(); }

fn rung_twice(bell: &Arc<Mutex<i64>>) -> i64 {
    let first = bell.lock().unwrap();
    let again = bell.lock().unwrap();
    *first + *again
}
fn log_book() -> RwLock<Vec<u8>> { RwLock::new(vec![3, 9]) }
fn read_back_too_soon(book: &RwLock<Vec<u8>>) -> usize {
    let mut entry = book.write().unwrap();
    entry.push(4);
    book.read().unwrap().len()
}
fn all_hands(hands: u32, hauls: u32) {
    let mut crew = Vec::new();
    for hand in 0..hands {
        crew.push(thread::spawn(move || {
            for haul in 0..hauls {
                println!(\"hand {hand} hauls {haul} of {hauls}, and {hand} holds fast\");
            }
        }));
    }
    for hand in crew {
        hand.join().unwrap();
    }
}
fn all_hands_groan(hands: u32, times: u32) {
    let mut crew = Vec::new();
    for hand in 0..hands {
        crew.push(thread::spawn(move || {
            for time in 0..times {
                eprintln!(\"hand {hand} groans, time {time} of {times}, does hand {hand}\");
            }
        }));
    }
    for hand in crew {
        hand.join().unwrap();
    }
}
fn piece_by_piece(look: fn() -> i64) -> i64 {
    thread::spawn(|| ()).join().unwrap();
    println!(\"a whole line\");
    let first = look();
    let two = String::from(\"the end of one\\nand the start\");
    print!(\"{two}\");
    let second = look();
    println!(\" of another\");
    let third = look();
    print!(\"no end to this one\");
    io::stdout().flush().unwrap();
    first + second + third + look()
}
fn said_and_muttered() {
    thread::spawn(|| ()).join().unwrap();
    print!(\"said, \");
    eprint!(\"and muttered, \");
    println!(\"and said again\");
}
fn half_a_line(then: fn() -> i64) -> i64 {
    thread::spawn(|| ()).join().unwrap();
    print!(\"half a line\");
    then()
}
fn in_bytes() {
    thread::spawn(|| ()).join().unwrap();
    print!(\"caf\");
    io::stdout().write_all(&[0xc3, 0xa9, b'!', b'\\n']).unwrap();
}
fn orders_ashore() -> Vec<String> {
    thread::spawn(|| std::env::args().collect::<Vec<String>>()).join().unwrap()
}
fn another_end(halyard: &Sender<u8>) -> Sender<u8> { halyard.clone() }
fn flags_flying(flags: &Receiver<u8>) -> String { format!(\"{:?}\", flags.try_recv()) }
fn in_hand(bell: &Arc<Mutex<i64>>) -> MutexGuard<'_, i64> { bell.lock().unwrap() }
fn is_in_hand(bell: &Arc<Mutex<i64>>) -> bool { bell.try_lock().is_err() }
")

(defun in-a-thread (thunk)
  "What THUNK returns in a thread of its own, or :STILL-WAITING after ten
seconds: so that a check of something that must not wait fails, and the run
does not wait with it."
  (sb-thread:join-thread (sb-thread:make-thread thunk) :timeout 10 :default :still-waiting))

(defun named-thread (name)
  "The Lisp thread called NAME that is still running, if there is one."
  (find-if (lambda (thread)
             (and (equal (sb-thread:thread-name thread) name)
                  (sb-thread:thread-alive-p thread)))
           (sb-thread:list-all-threads)))

(check "Rust is called from eight Lisp threads at once, and its statics are one set for them all"
       (let ((threads (loop for i below 8
                            collect (let ((i i))
                                      (sb-thread:make-thread
                                       (lambda () (dotimes (k 100) (pipe-up (+ (* i 100) k)))))))))
         (mapc #'sb-thread:join-thread threads)
         (list (hails)
               (equalp (watch-log) (coerce (loop for n below 800 collect n) 'vector))))
       '(800 t))
(check "a Lisp function is what a Rust thread runs, and what it returns is what `join` gives"
       (back-aboard (send-ashore (lambda () (* 6 7))))
       (rust:ok 42))
(check "an error of Lisp's ends the thread it is in, as a panic would: whoever joins is told, and it is said where errors are said"
       (let* ((said (make-string-output-stream))
              (hand (let ((*error-output* said))
                      (send-ashore (lambda () (error "the gangway is up"))))))
         (list (back-aboard hand)
               (let ((text (get-output-stream-string said)))
                 (and (search "panicked" text) (search "the gangway is up" text) t))))
       (list (rust:err "lost ashore") t))
(check "a panic in a Rust thread is not a condition in the thread that started it"
       (let* ((said (make-string-output-stream))
              (lost (let ((*error-output* said)) (overboard))))
         (list lost (and (search "the mast is down" (get-output-stream-string said)) t)))
       '(t t))
(check "a thread that Rust named is a Lisp thread of that name, for as long as it runs"
       (let* ((halyard (signal-halyard))
              (watcher (masthead "clrust-interop-lookout" (aref halyard 1)))
              (there (and (named-thread "clrust-interop-lookout") t)))
         (hoist (aref halyard 0) 9)
         (list there
               (seen watcher)
               (loop repeat 500
                     while (named-thread "clrust-interop-lookout")
                     do (sleep 0.01)
                     finally (return (and (named-thread "clrust-interop-lookout") t)))))
       '(t 9 nil))
(check "an Arc<Mutex<T>> is locked for whichever Lisp thread calls, and an Arc is counted as an Rc is"
       (let* ((bell (ships-bell 10))
              (threads (loop repeat 4
                             collect (sb-thread:make-thread
                                      (lambda () (dotimes (k 50) (ring bell)))))))
         (mapc #'sb-thread:join-thread threads)
         (list (ring bell) (rust:rc-strong-count bell)))
       '(211 1))
(check "what a thread prints goes where the code that started it was printing, a whole line at a time"
       (let ((said (make-string-output-stream)))
         (let ((*standard-output* said))
           (muster 4)
           (finish-output))
         (let ((text (get-output-stream-string said)))
           (sort (loop for start = 0 then (1+ end)
                       for end = (position #\Newline text :start start)
                       while end
                       collect (subseq text start end))
                 #'string<)))
       '("all aboard" "hand 0 aboard" "hand 1 aboard" "hand 2 aboard" "hand 3 aboard"))
;;; A stream that takes its time over each piece it is given, and notes
;;; whether a second thread came in meanwhile.
(defclass turnstile (sb-gray:fundamental-character-output-stream)
  ((lock :initform (sb-thread:make-mutex :name "turnstile") :reader turnstile-lock)
   (pieces :initform '() :accessor turnstile-pieces)
   (crowded :initform nil :accessor turnstile-crowded)))

(defun through-the-turnstile (stream piece)
  (if (sb-thread:grab-mutex (turnstile-lock stream) :waitp nil)
      (unwind-protect (progn (sleep 0.0005) (push piece (turnstile-pieces stream)))
        (sb-thread:release-mutex (turnstile-lock stream)))
      (setf (turnstile-crowded stream) t)))

(defmethod sb-gray:stream-write-char ((stream turnstile) character)
  (through-the-turnstile stream (string character))
  character)

(defmethod sb-gray:stream-write-string ((stream turnstile) string &optional (start 0) end)
  (through-the-turnstile stream (subseq string start end))
  string)

(check "threads that print at once reach the Lisp's stream one at a time, and a whole line at a time"
       (let ((said (make-instance 'turnstile)))
         (let ((*standard-output* said))
           (all-hands 8 40)
           (finish-output))
         (list (turnstile-crowded said)
               (every (lambda (piece) (char= (char piece (1- (length piece))) #\Newline))
                      (turnstile-pieces said))
               (equal (sort (loop for piece in (turnstile-pieces said)
                                  append (loop for start = 0 then (1+ end)
                                               for end = (position #\Newline piece :start start)
                                               while end
                                               collect (subseq piece start end)))
                            #'string<)
                      (sort (loop for hand below 8
                                  append (loop for haul below 40
                                               collect (format nil "hand ~D hauls ~D of 40, and ~D holds fast"
                                                               hand haul hand)))
                            #'string<))))
       '(nil t t))
(check "what the threads say on standard error comes the same way"
       (let ((said (make-instance 'turnstile)))
         (let ((*error-output* said))
           (all-hands-groan 8 40)
           (finish-output *error-output*))
         (list (turnstile-crowded said)
               (every (lambda (piece) (char= (char piece (1- (length piece))) #\Newline))
                      (turnstile-pieces said))
               (length (turnstile-pieces said))))
       '(nil t 320))
(check "a line is the Lisp stream's when it ends, the rest of what was printed with it stays, and a flush hands that over"
       (let ((seen '()))
         (with-output-to-string (*standard-output*)
           (let ((out *standard-output*))
             (piece-by-piece (lambda () (push (get-output-stream-string out) seen) 0))))
         (reverse seen))
       '("a whole line
" "the end of one
" "and the start of another
" "no end to this one"))
(check "where standard output and standard error are one stream, what is printed to them stays in order"
       (with-output-to-string (both)
         (let ((*standard-output* both) (*error-output* both))
           (said-and-muttered)))
       "said, and muttered, and said again
")
(check "a line that Rust left unfinished is a line that Lisp's FRESH-LINE ends"
       (with-output-to-string (*standard-output*)
         (half-a-line (lambda () (format t "~&and the rest~%") 0)))
       "half a line
and the rest
")
(check "bytes that a thread writes to a Lisp stream of characters come after what it printed, as text"
       (with-output-to-string (*standard-output*)
         (in-bytes))
       (format nil "caf~C!~%" (code-char 233)))
(check "a Sender that Lisp drops twice has gone once"
       (let* ((ends (signal-halyard))
              (first (aref ends 0))
              (second (another-end first)))
         (rust:drop-value first)
         (rust:drop-value first)
         (prog1 (list (flags-flying (aref ends 1))
                      (progn (hoist second 7) (flags-flying (aref ends 1))))
           (rust:drop-value second)))
       '("Err(Empty)" "Ok(7)"))
(check "a JoinHandle that Lisp drops leaves the thread to finish by itself"
       (let* ((gate (sb-thread:make-semaphore))
              (done (sb-thread:make-semaphore))
              (hand (send-ashore (lambda ()
                                   (sb-thread:wait-on-semaphore gate)
                                   (sb-thread:signal-semaphore done)
                                   0))))
         (rust:drop-value hand)
         (sb-thread:signal-semaphore gate)
         (and (sb-thread:wait-on-semaphore done :timeout 10) t))
       t)
(check "the thread that the Lisp started in is `main`, to Rust"
       (who-goes-there)
       (vector (rust:some "main") "ThreadId(1)"))
(check "a Lisp function that a thread runs is in the package of whoever started the thread"
       (let ((*package* (find-package :clrust-interop-test)))
         (back-aboard (send-ashore (lambda ()
                                     (if (eq *package* (find-package :clrust-interop-test)) 1 0)))))
       (rust:ok 1))
(check "a thread that Rust starts has the arguments that its starter had"
       (let ((rust:*args* '("prog" "from" "the starter")))
         (orders-ashore))
       #("prog" "from" "the starter"))
(check "and it reads where whoever started the thread was reading"
       (with-input-from-string (*standard-input* "four score")
         (back-aboard (send-ashore (lambda () (length (read-line))))))
       (rust:ok 10))
(check "a Lisp thread that calls Rust is a thread to Rust too: it has its Lisp name, and a number of its own"
       (flet ((asked (name)
                (sb-thread:join-thread
                 (sb-thread:make-thread (lambda () (list (who-goes-there) (who-goes-there)))
                                        :name name))))
         (let ((bosun (asked "bosun")) (cook (asked "cook")))
           (list (aref (first bosun) 0)
                 (aref (first cook) 0)
                 ;; the same thread is the same thread each time it asks
                 (equal (aref (first bosun) 1) (aref (second bosun) 1))
                 (equal (aref (first bosun) 1) (aref (first cook) 1)))))
       (list (rust:some "bosun") (rust:some "cook") t nil))
(check "so one that parks is woken when it is unparked, and not when another is"
       (let* ((selves (make-array 2 :initial-element nil))
              (parked (sb-thread:make-semaphore))
              (sleepers (loop for i below 2
                              collect (let ((i i))
                                        (sb-thread:make-thread
                                         (lambda ()
                                           (setf (aref selves i) (myself))
                                           (sb-thread:signal-semaphore parked)
                                           (asleep-until-called))
                                         :name (format nil "sleeper ~D" i))))))
         (sb-thread:wait-on-semaphore parked :n 2 :timeout 10)
         (rouse (aref selves 1))
         (list (sb-thread:join-thread (second sleepers) :timeout 10 :default :asleep)
               (progn (sleep 0.1) (sb-thread:thread-alive-p (first sleepers)))
               (progn (rouse (aref selves 0))
                      (sb-thread:join-thread (first sleepers) :timeout 10 :default :asleep))))
       '(1 t 1))
(check "the `main` of a program is the thread called main, whichever Lisp thread runs it"
       (let ((package (make-package "CLRUST-INTEROP-MAIN" :use '()))
             (said (make-string-output-stream)))
         (rust:eval "fn main() {
                         let me = std::thread::current();
                         println!(\"{:?} {:?}\", me.name(), me.id());
                     }"
                    :package package)
         (sb-thread:join-thread
          (sb-thread:make-thread (lambda ()
                                   (let ((*standard-output* said))
                                     (clrust::call-main package)))
                                 :name "galley"))
         (get-output-stream-string said))
       (format nil "Some(\"main\") ThreadId(1)~%"))
(check "a thread that locks a Mutex which it holds already panics: it does not wait for itself"
       (let ((bell (ships-bell 1)))
         (list (in-a-thread (lambda () (panic-message (rung-twice bell))))
               ;; The guard it did get was dropped on the way out. And Lisp
               ;; handled the panic, so no thread of Rust's ended: the lock
               ;; is free, and not poisoned.
               (is-in-hand bell)))
       '("this thread has the lock already, and would wait for itself for ever" nil))
(check "nor does one that asks to read an RwLock which it holds to write"
       (let ((book (log-book)))
         (list (in-a-thread (lambda () (panic-message (read-back-too-soon book))))
               (rust:ref-cell-value book)))
       (list "this thread has the lock already, and would wait for itself for ever"
             (coerce '(3 9 4) 'vector)))
(check "a guard that Rust returns to Lisp holds the lock until Lisp drops it"
       (let* ((bell (ships-bell 7))
              (guard (in-hand bell)))
         (list (is-in-hand bell)
               ;; another thread cannot have it meanwhile
               (in-a-thread (lambda () (is-in-hand bell)))
               (progn (rust:drop-value guard) (is-in-hand bell))
               (ring bell)))
       '(t t nil 8))
(check "what a Mutex holds is there for Lisp to read, and so is what an Arc points at"
       (let ((bell (ships-bell 12)))
         (list (rust:ref-cell-value (rust:rc-value bell))
               (typep (rust:rc-value bell) 'clrust::lock-cell)))
       '(12 t))

;;; ------------------------------------------------------------------
;;; What is made once, what each thread has of its own, and other programs

(rust:rust "
use std::cell::Cell;
use std::process::Command;
use std::sync::{LazyLock, OnceLock};

static CHART: LazyLock<Vec<&'static str>> = LazyLock::new(|| {
    println!(\"(the chart is unrolled)\");
    vec![\"shoal\", \"reef\"]
});
static PILOT: OnceLock<String> = OnceLock::new();

thread_local! {
    static SOUNDINGS: Cell<u32> = Cell::new(0);
}

fn hazards() -> usize { CHART.len() }
fn pilot() -> &'static str { PILOT.get_or_init(|| String::from(\"nobody\")) }
fn sound() -> u32 {
    SOUNDINGS.set(SOUNDINGS.get() + 1);
    SOUNDINGS.get()
}

fn hail(word: &str) -> bool { Command::new(\"echo\").arg(word).status().unwrap().success() }
fn overheard(word: &str) -> String {
    String::from_utf8(Command::new(\"echo\").arg(word).output().unwrap().stdout).unwrap()
}
")

(check "a LazyLock makes what it holds once, whether Lisp or Rust is the first to look"
       (let* ((chart nil) (count nil)
              (said (with-output-to-string (*standard-output*)
                      (setf chart (rust:lazy-value *chart*)
                            count (hazards)))))
         (list said chart count (eq chart (rust:lazy-value *chart*))))
       (list (format nil "(the chart is unrolled)~%") (vector "shoal" "reef") 2 t))
(check "a LazyCell is shown as one, and `{}` has nothing to show of it"
       (compile-error "let wake = std::cell::LazyCell::new(|| 5); println!(\"{}\", wake);")
       "error: `LazyCell<i32>` doesn't implement `Display`; try `{:?}` instead")
(check "a OnceLock is a box that Lisp can fill before Rust asks"
       (progn (setf (rust:ref-cell-value *pilot*) "a Lisp hand")
              (pilot))
       "a Lisp hand")
(check "each Lisp thread has its own of what `thread_local!` declares"
       (list (sound) (sound)
             (in-a-thread (lambda () (list (sound) (sound))))
             (sound)
             (rust:ref-cell-value (rust:local-key-value *soundings*)))
       '(1 2 (1 2) 3 3))
(check "what a child process prints comes to *standard-output*, wherever that leads"
       (let* ((went nil)
              (said (with-output-to-string (*standard-output*)
                      (setf went (hail "ahoy")))))
         (list said went))
       (list (format nil "ahoy~%") t))
(check "and what it was asked to hand back does not"
       (let* ((heard nil)
              (said (with-output-to-string (*standard-output*)
                      (setf heard (overheard "below")))))
         (list said heard))
       (list "" (format nil "below~%")))

;;; ------------------------------------------------------------------
;;; A module is a package, and what is `pub` in it is what the package exports

(defun stamp (tons) (* tons 100))

(rust:rust "
mod quarry {
    pub const DEPTH: u32 = 40;
    pub static SEAMS: [&str; 2] = [\"slate\", \"flint\"];

    #[derive(Debug, Clone, PartialEq)]
    pub struct Block { pub tons: u32, seam: u8 }

    impl Block {
        pub const LIMIT: u32 = 12;
        pub fn cut(tons: u32) -> Block { Block { tons, seam: 1 } }
        pub fn heft(&self) -> u32 { self.tons * seam_worth(self.seam) }
        fn halved(&self) -> u32 { self.tons / 2 }
    }

    #[derive(Debug, Clone, PartialEq)]
    pub struct Wedge(pub u32);

    #[derive(Debug, PartialEq)]
    pub enum Finish { Rough, Dressed(u8) }

    pub trait Haul { fn burden(&self) -> u32; }
    impl Haul for Block { fn burden(&self) -> u32 { self.tons + 1 } }

    fn seam_worth(seam: u8) -> u32 { seam as u32 + 2 }
    pub fn dress(block: &Block) -> Finish {
        if block.halved() > 2 { Finish::Dressed(block.seam) } else { Finish::Rough }
    }

    pub mod cart {
        extern \"Lisp\" { fn stamp(tons: u32) -> u32; }
        pub fn loads(tons: u32) -> u32 { tons / super::DEPTH + 1 }
        pub(crate) fn axles() -> u32 { 2 }
        pub fn docket(tons: u32) -> u32 {
            let sealed: u32 = lisp!(\"(stamp tons)\");
            sealed + stamp(1)
        }
    }
}

mod yard {
    pub use crate::quarry::cart::loads;
    pub use crate::quarry::Block;
    pub use crate::quarry::dress as finish;
    pub fn stack(blocks: &[Block]) -> u32 { blocks.iter().map(|block| block.tons).sum() }
}

mod depot {
    pub use crate::quarry::cart::*;
    use crate::quarry::Wedge;
    pub fn chock(wedge: &Wedge) -> u32 { wedge.0 + loads(1) }
}

fn tally() -> u32 {
    quarry::cart::loads(90) + yard::stack(&[quarry::Block::cut(5)]) + quarry::cart::axles()
}
")

(defun in-module (text)
  "What TEXT reads as here: a name with a module's package in front of it.
:UNREADABLE if that package has no such name to give."
  (handler-case (read-from-string text)
    (error () :unreadable)))

(defun exports (package-name)
  "The names that the package called PACKAGE-NAME exports, in order."
  (let ((package (find-package package-name)) (names '()))
    (when package
      (do-external-symbols (sym package) (push (symbol-name sym) names)))
    (sort names #'string<)))

(check "a module is a package, named after the crate's package and its own path"
       (mapcar (lambda (name) (and (find-package name) t))
               '("CLRUST-INTEROP-TEST.QUARRY" "CLRUST-INTEROP-TEST.QUARRY.CART"
                 "CLRUST-INTEROP-TEST.YARD"))
       '(t t t))
(check "in the crate's package, a module is known by its path alone"
       (list (package-name (symbol-package (in-module "quarry:dress")))
             (package-name (symbol-package (in-module "quarry.cart:loads"))))
       '("CLRUST-INTEROP-TEST.QUARRY" "CLRUST-INTEROP-TEST.QUARRY.CART"))
(check "and so are the crate's other modules, in a module's package"
       (let ((*package* (find-package "CLRUST-INTEROP-TEST.YARD")))
         (package-name (symbol-package (in-module "quarry.cart:loads"))))
       "CLRUST-INTEROP-TEST.QUARRY.CART")
(check "what is `pub` is what the package exports: with a struct, the fields that are"
       (exports "CLRUST-INTEROP-TEST.QUARRY")
       '("*SEAMS*" "+BLOCK.LIMIT+" "+DEPTH+" "BLOCK" "BLOCK-P" "BLOCK-TONS" "BLOCK.CUT" "BLOCK.HEFT"
         "DRESS" "FINISH" "FINISH-DRESSED" "FINISH-DRESSED-0" "HAUL" "HAUL.BURDEN"
         "MAKE-FINISH-DRESSED" "MAKE-WEDGE" "WEDGE" "WEDGE-0" "WEDGE-P"))
(check "`pub(crate)` is not for another crate, nor for another package"
       (exports "CLRUST-INTEROP-TEST.QUARRY.CART")
       '("DOCKET" "LOADS"))
(check "`pub use` hands on the symbols themselves: of a struct, all that its own package exports"
       (list (exports "CLRUST-INTEROP-TEST.YARD")
             (eq (in-module "yard:loads") (in-module "quarry.cart:loads"))
             (eq (in-module "yard:block") (in-module "quarry:block"))
             (funcall (in-module "yard:block-tons") (funcall (in-module "yard:block.cut") 6)))
       '(("+BLOCK.LIMIT+" "BLOCK" "BLOCK-P" "BLOCK-TONS" "BLOCK.CUT" "BLOCK.HEFT" "LOADS" "STACK")
         t t 6))
(check "`pub use path::*` hands on whatever is `pub` there"
       (list (exports "CLRUST-INTEROP-TEST.DEPOT")
             (funcall (in-module "depot:chock") (funcall (in-module "quarry:make-wedge") 4)))
       '(("CHOCK" "DOCKET" "LOADS") 5))
(check "a module's functions, called by the names it exports"
       (let ((block (funcall (in-module "quarry:block.cut") 4)))
         (list (funcall (in-module "quarry:block.heft") block)
               (funcall (in-module "quarry:block-tons") block)
               (funcall (in-module "quarry.cart:loads") 90)
               (funcall (in-module "quarry:haul.burden") block)
               (symbol-value (in-module "quarry:+depth+"))
               (funcall (in-module "yard:stack") (vector block block))))
       '(12 4 3 5 40 8))
(check "what is not `pub` is there for Lisp all the same, behind two colons"
       (list (in-module "quarry:seam-worth")
             (funcall (in-module "quarry::seam-worth") 1)
             (in-module "quarry:block.halved")
             (in-module "quarry.cart:axles"))
       '(:unreadable 3 :unreadable :unreadable))
(check "a struct with a field that is not `pub` is not for others to make"
       (list (in-module "quarry:make-block")
             (in-module "quarry:block-seam")
             (funcall (in-module "quarry:wedge-0") (funcall (in-module "quarry:make-wedge") 7)))
       '(:unreadable :unreadable 7))
(check "the crate itself is in the package it always was, which exports nothing for that"
       (list (tally) (exports "CLRUST-INTEROP-TEST"))
       '(10 ()))
(check "`lisp!` and `extern \"Lisp\"` in a module are read in the crate's package"
       (funcall (in-module "quarry.cart:docket") 3)
       400)
(check "an expansion says which package each name is in, and whether it is exported"
       (let* ((rust:*crate-package* (find-package :clrust-interop-test))
              (text (with-output-to-string (out)
                      (rust:expand "fn weighed() -> u32 { quarry::Block::cut(3).heft() + quarry::cart::axles() }"
                                   :stream out))))
         (list (and (search "(quarry:block.heft (quarry:block.cut 3))" text) t)
               (and (search "(quarry.cart::axles)" text) t)))
       '(t t))
(check "a private name is refused as rustc refuses it"
       (list (compile-error "fn peek() -> u32 { quarry::seam_worth(1) }")
             (compile-error "fn peek() -> u32 { quarry::Block::cut(1).halved() }")
             (compile-error "fn peek() -> u8 { quarry::Block::cut(1).seam }"))
       '("error[E0603]: function `seam_worth` is private"
         "error[E0624]: method `halved` is private"
         "error[E0616]: field `seam` of struct `Block` is private"))
(check "who may make a struct is asked last, and not of a program that is wrong some other way"
       (let ((source "mod crypt { pub struct Urn { ashes: u8 } }
                      fn fill() -> crypt::Urn { crypt::Urn { ashes: 1 } }"))
         (list (compile-error source)
               (compile-error (concatenate 'string source " fn weigh() -> u32 { \"heavy\" }"))))
       '("error[E0451]: field `ashes` of struct `Urn` is private"
         "error: mismatched types: expected `u32`, found `&str`"))

;;; What a module has can be defined again, a piece at a time, as anything can.
(rust:rust "
mod quarry {
    fn dress(block: &Block) -> Finish { Finish::Rough }
    pub fn seam_worth(seam: u8) -> u32 { seam as u32 + 5 }
}")
(check "what stops being `pub` stops being exported, and the other way about"
       (list (in-module "quarry:dress")
             (funcall (in-module "quarry:seam-worth") 1)
             (funcall (in-module "quarry:block.heft") (funcall (in-module "quarry:block.cut") 4)))
       '(:unreadable 6 24))

;;; Two modules may each have a type of one name: they are two Lisp types.
(rust:rust "
trait Swing { fn creak(&self) -> u32; }
mod north { pub struct Gate; impl crate::Swing for Gate { fn creak(&self) -> u32 { 1 } } }
mod south { pub struct Gate; impl crate::Swing for Gate { fn creak(&self) -> u32 { 2 } } }
")
(check "one name in two modules is two types, each with its own impl"
       (list (swing.creak (funcall (in-module "north:make-gate")))
             (swing.creak (funcall (in-module "south:make-gate")))
             (eq (in-module "north:gate") (in-module "south:gate")))
       '(1 2 nil))

(check "a function with the name of one of Lisp's is warned of where Lisp is read, in the crate's package: not in a module's"
       (let ((warnings (make-string-output-stream)))
         (let ((*error-output* warnings))
           (rust:eval "fn reverse(n: u8) -> u8 { 255 - n }
                       mod spar { pub fn length() -> u8 { 9 } pub fn count() -> u8 { 2 } }"
                      :package "RIGGING"))
         (let ((said (get-output-stream-string warnings)))
           (list (and (search (format nil "warning: `fn reverse` takes over the name REVERSE in the ~
                                           package RIGGING; to call Lisp's own REVERSE there, write cl:reverse")
                              said)
                      t)
                 (search "LENGTH" said)
                 (search "COUNT" said)
                 (funcall (find-symbol "LENGTH" "RIGGING.SPAR"))
                 (funcall (find-symbol "REVERSE" "RIGGING") 5))))
       '(t nil nil 9 250))

;;; An item that a function declares is kept in the module around the function, and
;;; not in its block. Where that would make one name two things, the program is
;;; refused, though Rust would have it: it is not given the wrong one.
(defparameter *twice-over*
  "error: `~A` is declared more than once in this module, counting what its functions declare: here an item of a function is kept in the module around it, where a name is one thing")
(check "a function's own item is not taken for the module's of that name"
       (compile-error "fn lead() -> u8 { 1 }
                       fn sound() -> u8 { fn lead() -> u8 { 2 } lead() }")
       (format nil *twice-over* "lead"))
(check "whichever of the two comes first"
       (compile-error "fn sound() -> u8 { fn lead() -> u8 { 2 } lead() }
                       fn lead() -> u8 { 1 }")
       (format nil *twice-over* "lead"))
(check "nor for the one that another function declares"
       (compile-error "fn port() -> u8 { const LIMIT: u8 = 3; LIMIT }
                       fn starboard() -> u8 { const LIMIT: u8 = 30; LIMIT }")
       (format nil *twice-over* "LIMIT"))
(check "nor a type for the type of another block"
       (compile-error "fn lamps() -> u8 {
                           let one = { struct Lamp(u8); Lamp(1).0 };
                           let two = { struct Lamp(u8, u8); Lamp(1, 2).1 };
                           one + two
                       }")
       (format nil *twice-over* "Lamp"))
(check "where each declares the same thing, it is that"
       (rust:eval "fn fore() -> u8 { fn lights() -> u8 { 2 } const MAST: u8 = 1; lights() + MAST }
                   fn aft() -> u8 { fn lights() -> u8 { 2 } const MAST: u8 = 1; lights() * 4 + MAST }
                   fore() * 10 + aft()"
                  :package "LIT-TWICE")
       39)

;;; A name that Rust knows with no `use`, a trait of the prelude, is not said to be
;;; out of scope where it is only that nothing is known here of what the path means:
;;; that would be to say what rustc says of a program that it refuses.
(check "a path through a trait of the prelude that is not known here is not said to be out of scope"
       (list (compile-error "fn labels(counts: &[u32]) -> Vec<String> { counts.iter().map(ToString::to_string).collect() }")
             (compile-error "fn longest(names: &[&str]) -> usize { names.iter().map(ExactSizeIterator::len).max().unwrap_or(0) }"))
       '("error: cannot find `ToString::to_string` in this scope"
         "error: cannot find `ExactSizeIterator::len` in this scope"))
(check "a name that nothing knows is, and so is a module that is not there"
       (list (compile-error "fn labels(counts: &[u32]) -> Vec<String> { counts.iter().map(ToText::to_text).collect() }")
             (compile-error "fn roll() -> u8 { dice::throw() }"))
       '("error[E0433]: cannot find type `ToText` in this scope"
         "error[E0433]: cannot find module or crate `dice` in this scope"))

;;; A type of the program's own that has the name of one of the library's hides
;;; it: what the library's has and the program's has not is then not there.
(check "a Duration of the program's own has no function of the library's Duration"
       (compile-error "mod galley {
                           pub struct Duration { pub watches: u32 }
                           impl Duration { pub fn from_secs(secs: u64) -> Duration { Duration { watches: (secs / 14_400) as u32 } } }
                           pub fn a_moment() -> Duration { Duration::from_millis(250) }
                       }")
       "error: cannot find function `Duration::from_millis` in this scope")
(check "nor a constant of it"
       (compile-error "mod galley {
                           pub struct Duration { pub watches: u32 }
                           pub fn for_ever() -> Duration { Duration::MAX }
                       }")
       "error: cannot find `galley::Duration::MAX` in this scope")
(check "and an Instant of the program's own cannot be asked the time"
       (compile-error "mod galley {
                           pub struct Instant;
                           pub fn cast_off() -> Instant { Instant::now() }
                       }")
       "error: cannot find function `Instant::now` in this scope")
(check "where the path says `time::`, it is the library's all the same"
       (rust:eval "mod galley {
                       pub struct Duration { pub watches: u32 }
                       pub fn a_moment() -> u128 { std::time::Duration::from_millis(250).as_millis() }
                       pub fn for_ever() -> bool { std::time::Duration::MAX > std::time::Duration::ZERO }
                   }
                   (galley::a_moment(), galley::for_ever())"
                  :package "GALLEY-TIME")
       #(250 t))
(check "a module that the program's own is out of sight of has not the library's either, until it says `use`"
       (flet ((refused (in-the-module)
                (handler-case
                    (progn (rust:eval (format nil "struct Duration { watches: u32 }
                                                   struct Instant;
                                                   mod bridge { ~A }"
                                              in-the-module)
                                      :package "OUT-OF-SIGHT")
                           nil)
                  (rust:rust-compile-error () t))))
         (list (refused "pub fn a_moment() -> u64 { Duration::from_millis(250).as_secs() }")
               (refused "pub fn for_ever() -> bool { Duration::MAX > Duration::ZERO }")
               (refused "pub fn cast_off() -> bool { Instant::now().elapsed().as_secs() < 60 }")
               (refused "use std::time::{Duration, Instant};
                         pub fn a_moment() -> u64 { Duration::from_millis(2500).as_secs() }
                         pub fn for_ever() -> bool { Duration::MAX > Duration::ZERO }
                         pub fn cast_off() -> bool { Instant::now().elapsed().as_secs() < 60 }")
               (funcall (find-symbol "A-MOMENT" "OUT-OF-SIGHT.BRIDGE"))
               (funcall (find-symbol "FOR-EVER" "OUT-OF-SIGHT.BRIDGE"))
               (funcall (find-symbol "CAST-OFF" "OUT-OF-SIGHT.BRIDGE"))))
       '(t t t nil 2 t t))

;;; ------------------------------------------------------------------
;;; `mod name;`: a program in several files

(defun write-text (name &rest lines)
  "Make the scratch file NAME, with LINES in it. => its path."
  (let ((path (scratch name)))
    (ensure-directories-exist path)
    (with-open-file (out path :direction :output :if-exists :supersede)
      (format out "~{~A~%~}" lines))
    path))

(defmacro load-error (file package)
  "What the error says that loading the Rust in FILE gives, or :LOADED."
  `(handler-case (progn (rust:load ,file :package ,package) :loaded)
     (rust:rust-compile-error (e) (princ-to-string e))))

(defvar *wharf* (write-text "wharf.rs"
                            "mod shed;"
                            "pub fn landed() -> u32 { shed::crates() + shed::loft::bales() }"))
(write-text "shed.rs" "pub mod loft;" "pub fn crates() -> u32 { 7 }")
(write-text "shed/loft.rs" "pub fn bales() -> u32 { 5 }" "" "fn dust() -> u32 { motes }")

(check "what is wrong in the file of a module is said of that file, with the line that it is in"
       (let ((said (load-error *wharf* "WHARF")))
         (list (subseq said 0 (position #\Newline said))
               (and (search (format nil "--> ~A:3:20~%" (namestring (scratch "shed/loft.rs"))) said) t)
               (and (search (format nil " 3 | fn dust() -> u32 { motes }~%") said) t)))
       '("error[E0425]: cannot find value `motes` in this scope" t t))

(write-text "shed/loft.rs" "pub fn bales() -> u32 { 5 }")
(check "a program in several files is loaded as one"
       (progn (rust:load *wharf* :package "WHARF")
              (list (funcall (find-symbol "LANDED" "WHARF"))
                    (funcall (find-symbol "BALES" "WHARF.SHED.LOFT"))
                    (sort (let ((names '()))
                            (do-external-symbols (s "WHARF.SHED" names) (push (symbol-name s) names)))
                          #'string<)))
       '(12 5 ("CRATES")))

(write-text "shed/mod.rs" "pub fn crates() -> u32 { 70 }")
(check "a module may not be in two files"
       (let ((said (load-error *wharf* "WHARF-TWICE")))
         (subseq said 0 (position #\Newline said)))
       (format nil "error[E0761]: file for module `shed` found at both ~S and ~S"
               (namestring (scratch "shed.rs")) (namestring (scratch "shed/mod.rs"))))
(delete-file (scratch "shed/mod.rs"))

(check "a module that has no file is said to have none, and where one would be looked for"
       (let ((said (load-error (write-text "jetty.rs" "mod piles;" "mod deck { pub mod planks; }")
                               "JETTY")))
         (list (subseq said 0 (position #\Newline said))
               (and (search (format nil "= help: to create the module `piles`, create file ~S or ~S~%"
                                    (namestring (scratch "piles.rs")) (namestring (scratch "piles/mod.rs")))
                            said)
                    t)
               (and (search (format nil "= help: to create the module `planks`, create file ~S or ~S~%"
                                    (namestring (scratch "deck/planks.rs"))
                                    (namestring (scratch "deck/planks/mod.rs")))
                            said)
                    t)))
       '("error[E0583]: file not found for module `piles`" t t))

(defun occurrences (piece text)
  "How many times PIECE is in TEXT."
  (loop with start = 0
        for at = (search piece text :start2 start)
        while at
        count t
        do (setf start (+ at (length piece)))))

;; what is wrong in each file of a program: the program's own file first,
;; then the files of its modules, in the order that they were read
(write-text "tug.rs" "use crate::lighter::Hook;"
            "pub fn pull() -> u8 { use super::winch::Drum; slack }")
(write-text "barge.rs" "use crate::lighter::Hook;"
            "pub fn pull() -> u8 { use super::winch::Drum; slack }")
(check "what is wrong in a program is said file by file: its own first, then those of its modules"
       (let* ((said (load-error (write-text "convoy.rs" "mod tug;" "mod barge;"
                                            "pub fn towed() -> u8 { hawser }")
                                "CONVOY"))
              (tug (namestring (scratch "tug.rs")))
              (barge (namestring (scratch "barge.rs"))))
         (flet ((at (file place) (search (format nil "--> ~A:~A~%" file place) said)))
           (list (subseq said 0 (position #\Newline said))
                 (occurrences "error[E0432]: unresolved import `crate::lighter`" said)
                 (occurrences "error[E0432]: unresolved import `super::winch`" said)
                 (occurrences "error[E0425]: cannot find value `slack` in this scope" said)
                 (and (at tug "1:12") (at tug "2:34") (at tug "2:47")
                      (at barge "1:12") (at barge "2:34") (at barge "2:47")
                      (< (at tug "1:12") (at tug "2:34") (at tug "2:47")
                         (at barge "1:12") (at barge "2:34") (at barge "2:47")))
                 (occurrences (format nil " 2 | pub fn pull() -> u8 { use super::winch::Drum; slack }~%")
                              said))))
       '("error[E0425]: cannot find value `hawser` in this scope" 2 2 2 t 4))

(write-text "sloop.rs" "// (one mast)" "pub fn jib(a: &str, b: &str) -> &str { a }")
(check "a lifetime that is not written in the file of a module is missed in that file"
       (let ((said (load-error (write-text "fleet.rs" "mod sloop;" "pub fn masts() -> u8 { 1 }")
                               "FLEET")))
         (list (subseq said 0 (position #\Newline said))
               (and (search (format nil "--> ~A:2:33~%" (namestring (scratch "sloop.rs"))) said) t)
               (and (search (format nil " 2 | pub fn jib(a: &str, b: &str) -> &str { a }~%") said) t)))
       '("error[E0106]: missing lifetime specifier" t t))

(check "a file is not a module of itself"
       (let ((said (load-error (write-text "eddy.rs" "mod eddy;" "pub fn turns() -> u8 { 3 }") "EDDY")))
         (subseq said 0 (position #\Newline said)))
       (format nil "error: circular modules: ~A -> ~:*~A" (namestring (scratch "eddy.rs"))))
(write-text "whirl.rs" "pub mod pool;")
(write-text "whirl/pool.rs" "#[cfg(test)] mod deep;" "pub fn depth() -> u8 { 9 }")
(check "the file of a module may say that modules of its own are in files, which are other modules than their namesakes"
       (progn (rust:load (write-text "tarn.rs" "mod whirl;" "mod pool { pub fn depth() -> u8 { 1 } }"
                                     "pub fn sounded() -> u8 { whirl::pool::depth() + pool::depth() }")
                         :package "TARN")
              (funcall (find-symbol "SOUNDED" "TARN")))
       10)

(write-text "whirl/pool/deep.rs"
            "use super::depth;"
            "#[test] fn it_is_deep_enough() { assert!(depth() > 8); }"
            "#[test] fn it_is_bottomless() { assert_eq!(depth(), 0, \"sounding\"); }")
(check "the tests of a program are those of all its files, each named by where its module is"
       (let ((report (with-output-to-string (out)
                       (rust:test (scratch "tarn.rs") :package "TARN-TESTED" :stream out))))
         (list (and (search (format nil "test whirl::pool::deep::it_is_deep_enough ... ok~%") report) t)
               (and (search (format nil "test whirl::pool::deep::it_is_bottomless ... FAILED~%") report) t)
               (and (search "1 passed; 1 failed; 0 ignored" report) t)))
       '(t t t))
(check "what a plain build leaves out is not looked for, and the next build is none the worse for it"
       (progn (delete-file (scratch "whirl/pool/deep.rs"))
              (rust:load (scratch "tarn.rs") :package "TARN")
              (funcall (find-symbol "SOUNDED" "TARN")))
       10)

(check "what is not read from a file has no files beside it"
       (compile-error "mod adrift; fn afloat() -> bool { true }")
       "error: `mod adrift;` is a module in a file of its own, which can only be found for a program that is in a file itself")
(check "the file of a module is where its name says: #[path] is not known here"
       (compile-error "#[path = \"lee/shore.rs\"] mod windward;")
       "error: `#[path]` is not supported: the file of `mod windward;` is looked for where its name says")

;;; ------------------------------------------------------------------
;;; #[test]: a program's tests, compiled when they are asked for and run from Lisp

(defvar *tides* (merge-pathnames "unit/tides.rs" (or *load-truename* *default-pathname-defaults*)))

(defmacro tested (&body call)
  "What CALL, which runs tests, returned: with what it said of them, and what
was printed meanwhile where a program prints."
  `(let* ((said (make-string-output-stream))
          (printed (make-string-output-stream))
          (values (let ((*standard-output* printed))
                    (multiple-value-list (,@(first call) :stream said)))))
     (list values (get-output-stream-string said) (get-output-stream-string printed))))

(defun says (text report) (and (search text (second report)) t))

(let ((whole (tested (rust:test *tides* :package "TIDE-CHECK"))))
  (check "the tests of a file are compiled and run: none failed? and how many passed, failed, were ignored, were left out"
         (first whole) '(nil 8 8 3 0))
  (check "what is said of them is what Rust's test runner says"
         (list (says (format nil "~%running 19 tests~%test outside_any_module ... ok~%") whole)
               (says "test tests::and_says_why - should panic ... ok" whole)
               (says "test tests::the_gauge_agrees ... ignored, the gauge is away for repair" whole)
               (says (format nil "---- tests::slack_water_is_the_first_hour stdout ----~%looking at three hours~%~%~
                                  thread 'tests::slack_water_is_the_first_hour' panicked:~%") whole)
               (says "test result: FAILED. 8 passed; 8 failed; 3 ignored; 0 measured; 0 filtered out;" whole))
         '(t t t t t))
  (check "what a test that passes printed is kept back, and nothing is printed but the report: `main` is not called"
         (list (says "measuring from the quay" whole) (third whole))
         '(nil "")))

(check "tests are picked by a piece of their names"
       (first (tested (rust:test *tides* :package "TIDE-CHECK" :filters '("spring" "fathoms"))))
       '(t 3 0 0 16))
(check "or by the whole of them"
       (first (tested (rust:test *tides* :package "TIDE-CHECK" :filters '("tests::in_fathoms" "spring") :exact t)))
       '(t 1 0 0 18))
(check "those that are ignored are run when that is asked for: alone"
       (first (tested (rust:test *tides* :package "TIDE-CHECK" :ignored t)))
       '(nil 2 1 0 16))
(check "or with the rest"
       (first (tested (rust:test *tides* :package "TIDE-CHECK" :include-ignored t :filters '("gauge" "outside"))))
       '(t 3 0 0 16))

(check "a test is a function like any other, in the package of its module"
       (with-output-to-string (*standard-output*)
         (funcall (find-symbol "THE-RANGE-IS-THE-DIFFERENCE" "TIDE-CHECK.TESTS")))
       (format nil "measuring from the quay~%"))
(check "and what only the tests want is there with them"
       (funcall (find-symbol "FATHOMS" "TIDE-CHECK") 3.6576d0)
       2d0)

(check "RUN-TESTS runs the tests that a package has, without compiling anything"
       (first (tested (rust:run-tests :package "TIDE-CHECK" :filters '("at_night"))))
       '(nil 1 2 0 16))
(check "or the ones that are named, and no others are counted"
       (first (tested (rust:run-tests :package "TIDE-CHECK"
                                      :names '("outside_any_module" "tests::a_wrong_answer_comes_back" "no_such_test")
                                      :filters '("a"))))
       '(nil 1 1 0 0))

(check "a test that is defined again is the test from then on"
       (progn
         (let ((rust:*cfg* (cons "test" rust:*cfg*)))
           (rust:eval "#[test] #[ignore = \"the tide is out\"] fn outside_any_module() { panic!(\"it is high water\"); }"
                      :package "TIDE-CHECK"))
         (let ((ignored (tested (rust:run-tests :package "TIDE-CHECK" :filters '("outside"))))
               (run (tested (rust:run-tests :package "TIDE-CHECK" :filters '("outside") :include-ignored t))))
           (list (first ignored) (says "test outside_any_module ... ignored, the tide is out" ignored)
                 (first run) (says (format nil "panicked:~%it is high water~%") run))))
       '((t 0 0 1 18) t (nil 0 1 0 18) t))

(check "a build that is not for testing has no tests in it, nor what stands under #[cfg(test)]"
       (progn
         (rust:load *tides* :package "TIDE-PLAIN")
         (list (first (tested (rust:run-tests :package "TIDE-PLAIN")))
               (find-package "TIDE-PLAIN.TESTS")
               (find-symbol "FATHOMS" "TIDE-PLAIN")
               (funcall (find-symbol "RANGE" "TIDE-PLAIN") 5.5d0 1.25d0)))
       '((t 0 0 0 0) nil nil 4.25d0))

(check "whatever Lisp signals in a test is the end of that test, and of no other"
       (let ((report (with-output-to-string (out)
                       (let ((rust:*cfg* (cons "test" rust:*cfg*)))
                         (rust:eval "#[test] fn aground() { let depth: i32 = lisp!(\"(error \\\"no bottom\\\")\"); assert!(depth > 0); }
                                     #[test] fn afloat() { assert!(1 + 1 == 2); }"
                                    :package "TIDE-LISP"))
                       (rust:run-tests :package "TIDE-LISP" :stream out))))
         (list (and (search (format nil "test afloat ... ok~%") report) t)
               (and (search (format nil "test aground ... FAILED~%") report) t)
               (and (search (format nil "thread 'aground' panicked:~%no bottom~%") report) t)
               (and (search "1 passed; 1 failed" report) t)))
       '(t t t t))

(check "a #[test] in a function is out of reach: it is warned of, and is no test"
       (let ((warnings (make-string-output-stream)))
         (let ((rust:*cfg* (cons "test" rust:*cfg*))
               (*error-output* warnings))
           (rust:eval "fn moored() -> u8 { #[test] fn below_decks() { panic!(\"unseen\"); } 4 }
                       #[test] fn on_deck() { assert_eq!(moored(), 4); }"
                      :package "TIDE-INNER"))
         (list (first (tested (rust:run-tests :package "TIDE-INNER")))
               (and (search "warning: cannot test inner items" (get-output-stream-string warnings)) t)))
       '((t 1 0 0 0) t))

(check "what is wrong with a test is said as rustc says it"
       (let ((rust:*cfg* (cons "test" rust:*cfg*)))
         (list (compile-error "#[test] fn wants(tide: u8) {}")
               (compile-error "#[test] fn answers() -> u8 { 3 }")
               (compile-error "struct Quay; impl Quay { #[test] fn inside() {} }")))
       '("error: functions used as tests can not have any arguments"
         "error[E0277]: the trait bound `u8: Termination` is not satisfied"
         "error: the `test` attribute may only be used on a free function"))

;;; ------------------------------------------------------------------
;;; (This one is the last: from here on `list` is Rust's, in this package.)

(check "a Rust fn does not clobber the Lisp function of the same name"
       (progn (handler-bind ((warning #'muffle-warning))
                (let ((*error-output* (make-broadcast-stream)))
                  (rust:eval "fn list(n: i32) -> i32 { n }" :package :clrust-interop-test)))
              (list (funcall (find-symbol "LIST" :clrust-interop-test) 5) (cl:list 5)))
       '(5 (5)))

(format t "~:[FAIL~;ok  ~] interop (~D checks~@[, ~D failed~])~%"
        (zerop *failures*) *checks* (and (plusp *failures*) *failures*))
(sb-ext:exit :code (if (zerop *failures*) 0 1))
