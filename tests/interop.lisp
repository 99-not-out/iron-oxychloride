;;;; interop.lisp -- the parts of clrust that rustc cannot check for us:
;;;; calls in both directions, panics as conditions, restarts, macros,
;;;; redefinition. Run by tests/run.sh:
;;;;
;;;;   sbcl --non-interactive --load tests/interop.lisp

(require :asdf)
(require :sb-posix)                     ; to look at a file's permissions
(require :sb-introspect)                ; and at what arguments a function takes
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

(defun headlines (said)
  "The first line of each error in SAID, which is all that an error said."
  (and (stringp said)
       (loop for line in (uiop:split-string said :separator '(#\Newline))
             when (uiop:string-prefix-p "error" line)
               collect line)))

(defmacro compile-errors (source)
  "The first line of every error that compiling SOURCE gives."
  `(headlines (handler-case (progn (rust:eval ,source :package :clrust-interop-test) :compiled)
                (rust:rust-compile-error (e) (princ-to-string e)))))

;;; ------------------------------------------------------------------
;;; The packages (docs/adr/0018)

(defun externals (package)
  (let ((names '()))
    (do-external-symbols (symbol package (sort names #'string<))
      (push (symbol-name symbol) names))))

(check "what a Lisp program uses is in RUST, and is still read as `clrust:name`: the same symbols, by the name that the one package had"
       (list (length (externals :rust))
             (equal (externals :clrust) (externals :rust))
             (eq (read-from-string "clrust:eval") 'rust:eval)
             (eq (read-from-string "clrust:rust-panic") 'rust:rust-panic)
             (prin1-to-string (read-from-string "clrust:rust-panic"))
             (package-name (find-package :clrust)))
       '(61 t t t "RUST:RUST-PANIC" "CLRUST.COMPILER"))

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
                                         (invoke-restart 'rust:use-index 0))))
         (third-of (make-array 2 :initial-contents '(7 8) :adjustable t :fill-pointer t)))
       7)
;; A handler that answers a panic with what will not do is not asked the same
;; thing over again: what it gave is a TYPE-ERROR, which is no panic. (Each
;; handler here gives up the second time it is asked, so a runtime that does
;; ask again fails these checks, and does not hang them.)
(defmacro asked-once (answer form)
  "What FORM comes to where a panic in it is answered by the form ANSWER: its
value, or (:type-error datum expected-type) where it ends in a type error; and
how many times there was a panic to answer."
  `(block answered
     (let ((asked 0))
       (list (handler-case
                 (handler-bind ((rust:rust-panic
                                  (lambda (c)
                                    (declare (ignore c))
                                    (when (> (incf asked) 1) (return-from answered :asked-again))
                                    ,answer)))
                   ,form)
               (type-error (e)
                 (list :type-error (type-error-datum e) (type-error-expected-type e))))
             asked))))

(defun two-of-them () (make-array 2 :initial-contents '(7 8) :adjustable t :fill-pointer t))

(check "a value of the wrong type from USE-VALUE is a type error: the panic is not signalled again"
       (asked-once (use-value "forty-one") (must :none))
       '((:type-error "forty-one" (signed-byte 32)) 1))
(check "so it is where a division by zero is given what is no number"
       (asked-once (use-value :nothing) (divide 1 0))
       '((:type-error :nothing integer) 1))
(check "an index from USE-INDEX that is out of range as well is a type error"
       (asked-once (invoke-restart 'rust:use-index 9) (third-of (two-of-them)))
       '((:type-error 9 (integer 0 (2))) 1))
(check "and so is one that is no index at all"
       (asked-once (invoke-restart 'rust:use-index "first") (third-of (two-of-them)))
       '((:type-error "first" (integer 0 (2))) 1))
(check "where Lisp returned the wrong type, and the handler gives another of the wrong type: a type error"
       (asked-once (use-value 4) (lying))
       '((:type-error 4 string) 1))
(check "that type error offers USE-VALUE in its turn, and a value that fits carries on"
       (block answered
         (let ((asked 0))
           (handler-bind ((rust:rust-panic
                            (lambda (c)
                              (declare (ignore c))
                              (when (> (incf asked) 1) (return-from answered :asked-again))
                              (use-value "forty-one")))
                          (type-error (lambda (c) (declare (ignore c)) (use-value 41))))
             (must :none))))
       42)
(check "an index that fits, given to that type error, is the one that is read"
       (block answered
         (let ((asked 0))
           (handler-bind ((rust:rust-panic
                            (lambda (c)
                              (declare (ignore c))
                              (when (> (incf asked) 1) (return-from answered :asked-again))
                              (invoke-restart 'rust:use-index 9)))
                          (type-error (lambda (c) (declare (ignore c)) (use-value 1))))
             (third-of (two-of-them)))))
       8)
(check "the restarts that a Lisp program asks for by name are the package's to give"
       (mapcar (lambda (name) (nth-value 1 (find-symbol name :rust)))
               '("USE-VALUE" "WRAP" "USE-INDEX"))
       '(:external :external :external))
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
;;; Macros: Rust's own, looked at from Lisp

(rust:rust "
macro_rules! ration { ($n:expr) => { $n * 2 }; }
macro_rules! double_ration { ($n:expr) => { ration!($n + 1) }; }
macro_rules! issue {
    ($name:ident, $each:expr) => {
        fn $name(crew: u32) -> u32 { let whole = crew * $each; whole + 1 }
    };
}
macro_rules! echo { ($($tree:tt)*) => { $($tree)* }; }
issue!(grog, 2);
")

(rust:rust "fn biscuit(crew: u32) -> u32 { double_ration!(crew) }")

(defun writes (source)
  "What RUST:MACROEXPAND-1 makes of SOURCE, in this file's crate."
  (handler-case (rust:macroexpand-1 source :package :clrust-interop-test)
    (rust:rust-compile-error (e)
      (let ((text (princ-to-string e)))
        (list :refused (subseq text 0 (position #\Newline text)))))))

(defun lines (&rest lines)
  (format nil "~{~A~^~%~}" lines))

(check "a macro_rules! macro writes an item, which is a Lisp function" (grog 10) 21)
(check "a macro stays defined for what is compiled after it" (biscuit 4) 10)
(check "and for RUST:EVAL" (rust:eval "ration!(20) + 2" :package :clrust-interop-test) 42)
(check "RUST:MACROEXPAND-1 shows what a call writes, as Rust"
       (multiple-value-list (rust:macroexpand-1 "ration!(3)" :package :clrust-interop-test))
       '("3 * 2" t))
(check "what was matched as an expression is one operand of what it is written into"
       (writes "ration!(3 + 4)") "(3 + 4) * 2")
(check "and is left bare where it stands alone"
       (writes "echo!(let wet = ration!(1 + 1); f(wet, ration!(2 - 1)))")
       (lines "let wet = ration!(1 + 1);" "f(wet, ration!(2 - 1))"))
(check "RUST:MACROEXPAND-1 goes one step" (writes "double_ration!(5)") "ration!(5 + 1)")
(check "RUST:MACROEXPAND goes on for as long as what is written is one call"
       (multiple-value-list (rust:macroexpand "double_ration!(5)" :package :clrust-interop-test))
       '("(5 + 1) * 2" t))
(check "an item is shown as it would be written"
       (writes "issue!(rum, 3);")
       (lines "fn rum(crew: u32) -> u32 {" "    let whole = crew * 3;" "    whole + 1" "}"))
(check "what is not a call of a macro is given back"
       (multiple-value-list (rust:macroexpand-1 "3 + 4" :package :clrust-interop-test))
       '("3 + 4" nil))
(check "so is a call with something after it"
       (multiple-value-list (rust:macroexpand-1 "ration!(3) + 4" :package :clrust-interop-test))
       '("ration!(3) + 4" nil))
(check "and a call of a macro that the compiler has of its own"
       (multiple-value-list (rust:macroexpand "println!(\"{}\", 1)" :package :clrust-interop-test))
       '("println!(\"{}\", 1)" nil))
(check "a macro that Lisp defined gives the tree that it returned"
       (multiple-value-list (rust:macroexpand-1 "square!(7)" :package :clrust-interop-test))
       '((:binary :mul (:lit-int 7 nil) (:lit-int 7 nil)) t))
(check "a call that no rule matches is refused, as the compiler refuses it"
       (writes "ration!()") '(:refused "error: unexpected end of macro invocation"))

;; what a macro wrote is shown as Rust is written, however it was spaced
(check "shown: a declaration" (writes "echo!(let v:Vec<u8>=vec![1,2];)") "let v: Vec<u8> = vec![1, 2];")
(check "shown: operators that stand before one thing, and between two"
       (writes "echo!(if a<b&&!done{-x}else{*p+&y})")
       (lines "if a < b && !done {" "    -x" "} else {" "    *p + &y" "}"))
(check "shown: a chain of calls, a closure and a turbofish"
       (writes "echo!(xs.iter().map(|x|x*2).collect::<Vec<_>>())")
       "xs.iter().map(|x| x * 2).collect::<Vec<_>>()")
(check "shown: the arms of a match"
       (writes "echo!(match n{0=>\"none\",1..=9=>\"few\",_=>\"many\"})")
       (lines "match n {" "    0 => \"none\"," "    1..=9 => \"few\"," "    _ => \"many\"" "}"))
(check "shown: a struct and its impl"
       (writes "echo!(struct P{x:i32,y:i32} impl P{fn new()->P{P{x:0,y:0}}})")
       (lines "struct P {" "    x: i32," "    y: i32" "}"
              "impl P {" "    fn new() -> P {" "        P { x: 0, y: 0 }" "    }" "}"))
(check "shown: lifetimes and bounds"
       (writes "echo!(fn f<'a,T:Clone+'a>(x:&'a mut T)->Option<&'a T>{None})")
       (lines "fn f<'a, T: Clone + 'a>(x: &'a mut T) -> Option<&'a T> {" "    None" "}"))
(check "shown: statements, one to a line"
       (writes "echo!(let s=&v[1..];let(a,b)=(-1,!c);x+=1;)")
       (lines "let s = &v[1..];" "let (a, b) = (-1, !c);" "x += 1;"))
(check "shown: closures"
       (writes "echo!(let f=move|a:i32,b|a+b;let g=||1;)")
       (lines "let f = move |a: i32, b| a + b;" "let g = || 1;"))
(check "shown: comparisons are not taken for type arguments"
       (writes "echo!(LIMIT<n||n>FLOOR)") "LIMIT < n || n > FLOOR")
(check "shown: an attribute and what it stands on"
       (writes "echo!(#[derive(Debug)]pub struct W(pub u8);)")
       (lines "#[derive(Debug)]" "pub struct W(pub u8);"))
(check "shown: a block among what a call is given"
       (writes "echo!(let crew=spawn(move||{haul(&rope);rope.len()});crew.join().unwrap();)")
       (lines "let crew = spawn(move || {" "    haul(&rope);" "    rope.len()" "});" "crew.join().unwrap();"))

(check "shown: a loop over a range"
       (writes "echo!(for n in 1..=9{tally+=n;})") (lines "for n in 1..=9 {" "    tally += n;" "}"))
(check "shown: ranges with an end missing"
       (writes "echo!(let s=&v[1..];let t=&v[..n];let w=..=9;)")
       (lines "let s = &v[1..];" "let t = &v[..n];" "let w = ..=9;"))
(check "shown: one branch or the other"
       (writes "echo!(if a>b{a}else{b})") (lines "if a > b {" "    a" "} else {" "    b" "}"))
(check "shown: what is in braces stays on its line if it is short"
       (writes "echo!(let l=Light{name:\"skerry\",flashes:3};)")
       "let l = Light { name: \"skerry\", flashes: 3 };")
(check "shown: and has a line for each part if it is long"
       (writes "echo!(let l=Light{name:\"skerry\",flashes:3,period:15,sector:\"white over red\"};)")
       (lines "let l = Light {" "    name: \"skerry\"," "    flashes: 3," "    period: 15,"
              "    sector: \"white over red\"" "};"))
(check "shown: the arms of a match that a statement ends with"
       (writes "echo!(let grade=match n{0=>\"none\",_=>\"many\"};)")
       (lines "let grade = match n {" "    0 => \"none\"," "    _ => \"many\"" "};"))

(rust:rust "macro_rules! served { ($first:expr, $rest:expr) => { mess($first, $rest * 2) }; }
            macro_rules! sounded { ($depth:literal) => { $depth.abs() }; }")
(check "shown: what was matched as an expression is bare where it is all there is between two commas"
       (writes "served!(1 + 2, 3 + 4)") "mess(1 + 2, (3 + 4) * 2)")
(check "shown: a number with its sign was matched as one thing, and is written as one"
       (writes "sounded!(-4)") "(-4).abs()")

;; whatever the printer is given, what it writes reads back as the tokens
;; that it was given: every Rust file of the tests is tried, and that is most
;; of the Rust that there is to write here
(defun reread ()
  "Write out the tokens of each Rust file under tests/ and examples/, and read
what was written. => (how many files . those that did not read back as the
tokens they were)."
  (let* ((tests (directory-namestring (or *load-truename* *default-pathname-defaults*)))
         (files (remove-duplicates
                 (append (directory (merge-pathnames "**/*.rs" tests))
                         (directory (merge-pathnames "../examples/*.rs" tests)))
                 :test #'equal))
         (tried 0)
         (wrong '()))
    (dolist (file files (cons tried (nreverse wrong)))
      (let* ((toks (ignore-errors (clrust::tokenize (clrust::read-file file))))
             (again (and toks (ignore-errors (clrust::tokenize (clrust::tokens-code toks))))))
        (when toks
          (incf tried)
          (unless (and again
                       (= (length toks) (length again))
                       (every (lambda (a b)
                                (and (eq (clrust::tok-kind a) (clrust::tok-kind b))
                                     (equalp (clrust::tok-val a) (clrust::tok-val b))))
                              toks again))
            (push (file-namestring file) wrong)))))))

(defparameter *reread* (reread))
(check "shown: every Rust file of the tests is written out" (> (car *reread*) 200))
(check "shown: and each of them reads back as the tokens that it was" (cdr *reread*) '())

;; how deep a macro may call itself is the crate's to say, and it stays said
(rust:eval "#![recursion_limit = \"8\"]
            macro_rules! fakes { () => { 0 }; ($coil:tt $($more:tt)*) => { 1 + fakes!($($more)*) }; }"
           :package "SHALLOW")
(check "a crate's #![recursion_limit] holds for what is compiled for it later: as deep as it says"
       (rust:eval "fakes!(o o o o o o o)" :package "SHALLOW") 7)
(check "and no deeper"
       (handler-case (rust:eval "fakes!(o o o o o o o o)" :package "SHALLOW")
         (rust:rust-compile-error (e)
           (let ((text (princ-to-string e)))
             (subseq text 0 (position #\Newline text)))))
       "error: recursion limit reached while expanding `fakes!`")

;; a trait that nothing is known of by its name: Rust knows none by it either,
;; if it is one name that no `use` could have brought in and that is not in
;; Rust's prelude, and then it is refused as rustc refuses it
(check "a trait that Rust has none by the name of is said to be that, as rustc says it"
       (compile-error "struct Lamp; fn carried(lamp: &dyn Portable) {}")
       "error[E0405]: cannot find trait `Portable` in this scope")
(check "one of Rust's prelude that is not known here is refused, but not as unknown to Rust"
       (compile-error "fn trimmed<T: AsyncFn>(lamp: T) -> T { lamp }")
       "error: the standard library's `std::ops::AsyncFn` is not supported")
(check "nor is one that a `use` brought in"
       (compile-error "use std::process::Termination; fn trimmed<T: Termination>(lamp: T) -> T { lamp }")
       "error: the standard library's `std::process::Termination` is not supported")

;; What a type of the program's lends by an `impl Borrow` of its own is what a map
;; is asked for one of its keys by (tests/keys_that_lend.rs), and not what a row
;; of them is joined as. Rust has that as well, so it is not said to be a mistake.
(let ((name "#[derive(PartialEq, Eq, Hash, PartialOrd, Ord)]
             struct Name(String);
             impl std::borrow::Borrow<str> for Name { fn borrow(&self) -> &str { &self.0 } }
             ")
      (refused "error: `Name` is to be taken for the `str` that it lends by an `impl Borrow` of the program's, and clrust does not carry that out yet"))
  (check "a row is not joined as what a program's `impl Borrow` lends"
         (compile-error (concatenate 'string name "fn all(row: &[Name]) -> String { row.join(\", \") }"))
         refused))

;; A function of a trait that is kept as a value is the function of whichever
;; type the call after it says. Where nothing does, that is what is said: the
;; first type that has the trait is not taken for it.
(check "a trait's function kept as a value, where two types have it and nothing says which"
       (compile-error "trait Tally { fn count(&self) -> usize; }
                       struct Jar(usize);
                       struct Tin(usize);
                       impl Tally for Jar { fn count(&self) -> usize { self.0 } }
                       impl Tally for Tin { fn count(&self) -> usize { self.0 * 10 } }
                       fn counted() { let count = Tally::count; }")
       "error: type annotations needed: `Tally::count(..)` does not say whose implementation it means; write `<Type as Tally>::count(..)`")
(check "and so it is of one that takes the value itself"
       (compile-error "trait Tally { fn spent(self) -> usize; }
                       struct Jar(usize);
                       struct Tin(usize);
                       impl Tally for Jar { fn spent(self) -> usize { self.0 } }
                       impl Tally for Tin { fn spent(self) -> usize { self.0 * 10 } }
                       fn counted() { let spent = Tally::spent; }")
       "error: type annotations needed: `Tally::spent(..)` does not say whose implementation it means; write `<Type as Tally>::spent(..)`")
(check "nor one that a `use` of all that a module has may have brought in"
       (compile-error "use std::process::*; fn trimmed<T: Termination>(lamp: T) -> T { lamp }")
       "error: the standard library's `std::process::Termination` is not supported")
(check "nor one that is named by its path"
       (compile-error "fn carried(lamp: &dyn std::process::Termination) {}")
       "error: the standard library's `std::process::Termination` is not supported")
(check "an impl that is refused for a reason of this compiler's own is all that is said"
       (compile-errors "struct Lamp; impl std::process::Termination for Lamp {}
                        fn trimmed() -> u32 { no_such_wick }")
       '("error: the standard library's `std::process::Termination` is not supported"))
(check "and so is a trait that asks for one that is not known here"
       (compile-errors "use std::process::Termination; trait Keyed: Termination {}
                        fn trimmed() -> u32 { no_such_wick }")
       '("error: the standard library's `std::process::Termination` is not supported"))

;; What Rust's library has and this one has not is declared for its name: a
;; module with all that is in it, or one thing. A `use` may bring it in, and
;; the program is refused where it makes something of it: in this compiler's
;; words, since rustc has nothing to say against it.
(check "a `use` of something in a module that is not made here is no mistake by itself"
       (compile-errors "use std::backtrace::{self, Backtrace}; use std::arch::asm; fn idle() -> u8 { 3 }")
       '())
(check "what is made of it is refused, and not as unknown to Rust"
       (compile-error "use std::backtrace::Backtrace; fn traced() { let _way = Backtrace::capture(); }")
       "error: the standard library's `std::backtrace` is not supported")
(check "and so is something in such a module that is named by its path, as a type"
       (compile-error "fn traced(way: std::backtrace::Backtrace) {}")
       "error: the standard library's `std::backtrace` is not supported")
(check "one type of a module that is made here, by its path"
       (compile-error "fn dialled(line: std::net::UdpSocket) {}")
       "error: the standard library's `std::net::UdpSocket` is not supported")
(check "and by the path of a module in it that a `use` brought in"
       (compile-error "use std::os::unix::net; fn dialled(line: net::UnixStream) {}")
       "error: the standard library's `std::os::unix::net` is not supported")
(check "one type of a module that is made here, and that is not"
       (compile-error "use std::num::IntErrorKind; fn nothing() -> IntErrorKind { IntErrorKind::Empty }")
       "error: the standard library's `std::num::IntErrorKind` is not supported")
(check "one function, by its path"
       (compile-error "fn alone(one: &mut u8) -> &mut [u8; 1] { std::array::from_mut(one) }")
       "error: the standard library's `std::array::from_mut` is not supported")
(check "and one that `core` has, by that path"
       (compile-error "fn alone(one: &mut u8) -> &mut [u8] { core::slice::from_mut(one) }")
       "error: the standard library's `std::slice::from_mut` is not supported")
(check "one that `core` has and `std` hands on, by `core`'s path"
       (compile-error "fn spelled(letter: core::ffi::c_char) -> usize { 0 }")
       "error: the standard library's `std::ffi::c_char` is not supported")
(check "and what `std` has there and `core` has not is no name of `core`'s"
       (compile-error "fn spelled(text: &core::ffi::OsStr) -> usize { 0 }")
       "error[E0425]: cannot find type `OsStr` in module `core::ffi`")
(check "a name that neither library has is refused as rustc refuses it"
       (compile-error "fn dialled() { let _line = std::fs::TcpStream::connect(\"quay\"); }")
       "error[E0433]: cannot find `TcpStream` in `fs`")

;; compile_error! in a statement of the prompt's: it is at the head of one
;; that it leaves the prompt's names in doubt, as where an item stands
(check "compile_error! at the head of a statement of the prompt's leaves the names there in doubt"
       (compile-errors "compile_error!(\"the lights are out\"); fn watch() -> u32 { no_such_lamp }")
       '("error: the lights are out"))
(check "and further into a statement it leaves none in doubt"
       (compile-errors "let lights: u32 = compile_error!(\"the lights are out\");
                        fn watch() -> u32 { no_such_lamp }")
       '("error: the lights are out" "error[E0425]: cannot find value `no_such_lamp` in this scope"))

(check "the things in an array have commas between them"
       (compile-error "fn pair() -> [u8; 2] { [1 2] }") "error: expected `,`, found `2`")

;; what a file is to include is from the folder of the file that says so: of a
;; text that is in no file, from the folder that Lisp is in
(let ((*default-pathname-defaults*
        (merge-pathnames "files/" (or *load-truename* *default-pathname-defaults*))))
  (check "a file is included by a program that is in no file: from the folder that Lisp is in"
         (rust:eval "include_str!(\"charts/form.txt\")" :package :clrust-interop-test)
         "{} at {:>3}")
  (check "and an expression"
         (rust:eval "{ let (base, tide) = (4, 2); include!(\"charts/depth.in\") }"
                    :package :clrust-interop-test)
         9)
  (check "and items, where a statement could be as well: the file tells which"
         (progn (rust:eval "include!(\"charts/marks.in\");" :package "MARKED")
                (rust:eval "MARKS[1].1 + 1" :package "MARKED"))
         12)
  (check "and the modules that it declares are in files beside it"
         (progn (rust:eval "include!(\"charts/items.rs\");" :package "SCALED")
                (rust:eval "annex::describe()" :package "SCALED"))
         "main::annex Compass { bearing: 90 }"))
(check "a file that is not there is said not to be, by the library's path too"
       (compile-error "fn manifest() -> &'static str { ::core::include_str!(\"manifest.txt\") }")
       "error: couldn't read `manifest.txt`: No such file or directory (os error 2)")
(check "and where items are"
       (compile-error "include!(\"stores.rs\");")
       "error: couldn't find file `stores.rs`")
;; the standard library's macros, where they are not read
(check "one that is known, where it is not read: in a pattern"
       (compile-error "fn hailed(call: &str) -> bool { match call { format!(\"ahoy\") => true, _ => false } }")
       "error: `format!` is not supported here: only where an expression is read")
(check "or where an item is, by the library's path"
       (compile-error "mod quay { std::println!(\"cast off\"); }")
       "error: `println!` is not supported here: only where an expression is read")
(check "the library's own are not the program's: `std::lisp!` is nobody's"
       (compile-error "fn sum() -> i32 { std::lisp!(\"(+ 1 2)\") }")
       "error[E0433]: cannot find `lisp` in `std`")

;; a macro is called by its name: it is no item here, to be named by a path
;; or brought in by a `use`, and that is said where Rust would have it be one
(check "a macro that is called by a path through a module, which it has not"
       (compile-error "mod locker { macro_rules! spare { () => { 1 }; } }
fn drawn() -> i32 { locker::spare!() }")
       "error: `locker::spare!` is not supported: a macro is called by its name, or as `crate::spare!` if it is exported")
(check "and one of the standard library's, by a path through one of its modules"
       (compile-error "fn berth(n: &u8) -> bool { std::arch::asm!(\"nop\"); true }")
       "error: the standard library's `std::arch::asm!` is not supported")
(check "a `use` of what is no macro is an import that names nothing, as it was"
       (compile-error "mod locker { macro_rules! spare { () => { 1 }; } pub(crate) use spar; }")
       "error[E0432]: unresolved import `spar`")

;; the call around a place in a program, as the editor asks for it: nothing
;; of the program has to be compiled first, and the macros that are known at
;; that place are the ones that count
(defparameter *loft* "macro_rules! ply { ($n:expr) => { $n * 2 }; }
mod loft {
    macro_rules! strand { ($n:expr) => { ply!($n + 1) }; }
    pub fn rope() -> i32 { strand!(3) + ply!(strand!(4)) }
    pub fn frayed() -> i32 { strand!() }
    pub fn said() { println!(\"{}\", unknown_knot!(1)); }
    pub fn spliced() -> i32 { crate::whipping!(9) }
}
#[macro_export]
macro_rules! whipping { ($n:expr) => { $n - 1 }; }
")

(defun written-at (text &key all (within 0))
  "What the editor is told of the macro call at TEXT in *LOFT*, or WITHIN
characters into it: what the macro wrote and the text of the call, or what
there is to say instead."
  (let* ((place (search text *loft*))
         (answer (clrust::emacs-macroexpand-at *loft* (+ place within) :all all
                                               :package :clrust-interop-test)))
    (if (and (eq (first answer) :ok) (third answer))
        (list (second answer) (subseq *loft* (third answer) (fourth answer)))
        (list (first answer)
              (subseq (second answer) 0 (position #\Newline (second answer)))))))

(check "the call at the cursor, in a module whose macros nobody has compiled"
       (written-at "strand!(3)") '("ply!(3 + 1)" "strand!(3)"))
(check "and all the way" (written-at "strand!(3)" :all t) '("(3 + 1) * 2" "strand!(3)"))
(check "the cursor may be anywhere in the call" (written-at "strand!(3)" :within 9)
       '("ply!(3 + 1)" "strand!(3)"))
(check "of two calls it is the inner one that the cursor is in"
       (written-at "strand!(4)") '("ply!(4 + 1)" "strand!(4)"))
(check "or the outer one, on its name"
       (written-at "ply!(strand!(4))") '("strand!(4) * 2" "ply!(strand!(4))"))
(check "a call in a macro's definition is shown as it is first written"
       (written-at "ply!($n + 1)") '("(3 + 1) * 2" "ply!($n + 1)"))
(check "a call by the crate's path is all of it, from `crate` on"
       (written-at "crate::whipping!(9)") '("9 - 1" "crate::whipping!(9)"))
(check "a call that its macro has no rule for" (written-at "strand!()")
       '(:error "error: unexpected end of macro invocation"))
(check "a call of a macro that there is not" (written-at "unknown_knot!(1)")
       '(:error "error: cannot find macro `unknown_knot` in this scope"))
(check "a call of a macro that the compiler has of its own" (written-at "println!")
       '(:ok "`println!` is the compiler's own macro: it writes no Rust to show"))
(check "and a place where no macro is called" (written-at "pub fn rope")
       '(:ok "no macro is called here"))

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

;;; The variants of an enum that has very many of them share a struct, which
;;; those of a smaller one do not.
(defun pennants (count)
  "What is read off three values of an enum of COUNT variants with a field, and
one without: it is defined, or defined again."
  (handler-bind ((warning #'muffle-warning))
    (let ((*error-output* (make-broadcast-stream)) (last (1- count)))
      (rust:eval (format nil "#[derive(Debug, Clone, PartialEq)]
                              enum Pennant { Furled, ~{P~D(u32)~^, ~} }"
                         (loop for i below count collect i))
                 :package :clrust-interop-test)
      (rust:eval (format nil "fn hoist_pennant(n: u32) -> Pennant {
                                  if n == 0 { Pennant::Furled } else { Pennant::P~D(n) }
                              }
                              fn read_pennant(p: &Pennant) -> u32 {
                                  match p { Pennant::Furled => 0, ~{Pennant::P~D(n) => *n + ~D~^, ~} }
                              }"
                         last (loop for i below count collect i collect i))
                 :package :clrust-interop-test)))
  (let ((hoisted (funcall 'hoist-pennant 7)))
    (list (funcall 'read-pennant hoisted) (funcall 'read-pennant (funcall 'hoist-pennant 0))
          ;; (a test that SBCL compiled before there was such a type keeps to what
          ;; the type was when it was first asked)
          (locally (declare (notinline typep))
            (mapcar (lambda (x) (and (typep x 'pennant) t)) (list hoisted :furled 7)))
          (prin1-to-string hoisted))))
(check "an enum may come to have very many variants, and few again"
       (mapcar #'pennants '(3 20 21 4))
       '((9 0 (t t nil) "#<P2(7)>") (26 0 (t t nil) "#<P19(7)>")
         (27 0 (t t nil) "#<P20(7)>") (10 0 (t t nil) "#<P3(7)>")))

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
       (list (span<i32> (vector 5 1)) (span<f64> (vector 1d0)))
       '(#(1 5) #(1d0 1d0)))
(check "whose docstring is its signature for those types"
       (documentation 'span<i32> 'function) "fn span::<i32>(items: &[i32]) -> (i32, i32)")
(check "a generic struct is a Lisp struct for each set of types"
       (let ((made (tagged)))
         (list (type-of made) (tagged<i32>-value made) (princ-to-string made)))
       '(tagged<i32> 7 "#<Tagged { tag: \"n\", value: 7 }>"))
(rust:eval "
#[derive(Debug, Clone, PartialEq)]
struct Coil<T, const TURNS: usize> { at: [T; TURNS] }
impl<T: Copy, const TURNS: usize> Coil<T, TURNS> {
    const LAST: usize = TURNS - 1;
    fn of(x: T) -> Self { Coil { at: [x; TURNS] } }
    fn outer(&self) -> T { self.at[Self::LAST] }
}
struct Hatch<const OPEN: bool>;
fn coil() -> Coil<u8, 4> { Coil::of(7) }
fn outer() -> u8 { coil().outer() }
fn hatch() -> Hatch<true> { Hatch }
fn weight<const N: usize>(of: [u32; N]) -> u32 { of.iter().sum::<u32>() + N as u32 }
fn weights() -> (u32, u32) { (weight([1, 2, 3]), weight([4])) }
" :package :clrust-interop-test)
(check "a value that a const parameter stands for is part of the name, as a type is"
       (let ((made (coil)))
         (list (type-of made) (coil<u8*4>-at made) (outer) (type-of (hatch))))
       '(coil<u8*4> #(7 7 7 7) 7 hatch<true>))
(check "a function for each value it is used with"
       (list (weights) (weight<3> (vector 1 1 1)) (weight<1> (vector 5)) (fboundp 'weight<2>))
       '(#(9 5) 6 6 nil))
(check "and for another when Rust asks for it"
       (list (rust:eval "weight::<2>([1, 1])" :package :clrust-interop-test)
             (documentation 'weight<2> 'function))
       '(4 "fn weight::<2>(of: [u32; 2]) -> u32"))
(check "a constant that depends on it is a constant for each"
       (list +coil<u8*4>.last+
             (rust:eval "Coil::<char, 9>::LAST" :package :clrust-interop-test)
             (symbol-value (find-symbol "+COIL<CHAR*9>.LAST+" :clrust-interop-test)))
       '(3 8 8))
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
       "error[E0277]: the trait bound `String: Copy` is not satisfied")
(check "the type parameters have to follow from the call"
       (and (search "type annotations needed" (compile-error "let t = Tagged::new(\"x\", None);")) t))
(check "what a generic body asks that no bound promises is refused where it is written"
       (let ((text (handler-case
                       (progn (rust:eval "fn doubled<T>(x: T) -> T { x + x }  fn use_it() -> &'static str { doubled(\"a\") }"
                                         :package :clrust-interop-test)
                              "")
                     (rust:rust-compile-error (e) (princ-to-string e)))))
         (list (and (search "error[E0369]: cannot add `T` to `T`" text) t)
               (search "doubled::<" text)))
       '(t nil))
(check "and it is refused though nothing uses it"
       (compile-error "fn never_used<T>(x: T) -> usize { x.len() }")
       "error[E0599]: no method named `len` found for type parameter `T` in the current scope")
(check "what is wrong for one set of types names the types"
       (let ((text (handler-case
                       (progn (rust:eval "fn twice<T>(x: T) -> (T, T) { (x, x) }  fn use_it() -> (String, String) { twice(String::new()) }"
                                         :package :clrust-interop-test)
                              "")
                     (rust:rust-compile-error (e) (princ-to-string e)))))
         (list (and (search "error[E0382]: use of moved value: `x`" text) t)
               (and (search "twice::<String>" text) t)))
       '(t t))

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

(check "size_of says so for what the machine's own libraries decide, rather than guess"
       (compile-error "enum Signal { Flag(u8), Lamp(std::sync::Mutex<bool>) }
                       fn signal_bytes() -> usize { std::mem::size_of::<Signal>() }")
       "error: `size_of` is not known for `Signal`: nothing here is laid out in memory the way rustc would do it, and what it would make of this type is not worked out")
(check "... for a closure, whose size is what it captured"
       (and (search "`size_of_val` is not known for `fn(i32) -> i32`"
                    (compile-error "fn closure_bytes() -> usize { let twice = |x: i32| x * 2; std::mem::size_of_val(&twice) }"))
            t))
(check "... and for what points to one, or to a `dyn Fn`, which is of the same type here"
       (and (search "`size_of` is not known for `Box<fn()>`"
                    (compile-error "fn boxed_bytes() -> usize { std::mem::size_of::<Box<dyn Fn()>>() }"))
            t))
(check "size_of of nothing in particular"
       (compile-error "fn no_bytes() -> usize { std::mem::size_of() }")
       "error[E0282]: type annotations needed")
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
(check "a program can implement Write for a struct or an enum, and not for a Box of one"
       (compile-error "use std::io::{self, Write};
                       enum Valve { Open, Shut }
                       impl Write for Box<Valve> {
                           fn write(&mut self, buf: &[u8]) -> io::Result<usize> { Ok(buf.len()) }
                           fn flush(&mut self) -> io::Result<()> { Ok(()) }
                       }")
       "error: `Write` can only be implemented for a struct or an enum here, not for `Box<Valve>`")
(uiop:delete-directory-tree *scratch* :validate (lambda (dir) (search "clrust-interop-" (namestring dir))))

;;; ------------------------------------------------------------------
;;; Sockets: a Rust TcpStream is a socket of SBCL's, and one that Lisp made
;;; is a TcpStream (docs/adr/0038)

(rust:rust "
use std::io::{self, BufRead, BufReader, Read, Write};
use std::net::{IpAddr, SocketAddr, TcpListener, TcpStream};

fn quay() -> io::Result<TcpListener> { TcpListener::bind((\"127.0.0.1\", 0)) }
fn berth(quay: &TcpListener) -> u16 { quay.local_addr().unwrap().port() }
fn hail_port(port: u16) -> io::Result<TcpStream> { TcpStream::connect((\"127.0.0.1\", port)) }
fn next_ship(quay: &TcpListener) -> io::Result<TcpStream> { Ok(quay.accept()?.0) }
fn signal(mut ship: &TcpStream, flags: &str) -> io::Result<()> { ship.write_all(flags.as_bytes()) }
fn answer(ship: &TcpStream) -> io::Result<String> {
    let mut line = String::new();
    BufReader::new(ship).read_line(&mut line)?;
    Ok(line)
}
fn far_end(ship: &TcpStream) -> io::Result<SocketAddr> { ship.peer_addr() }
fn let_go(ship: TcpStream) { drop(ship); }
fn home() -> IpAddr { IpAddr::from([127, 0, 0, 1]) }
fn sum_of(mut input: impl Read) -> u32 { let mut all = Vec::new(); input.read_to_end(&mut all).unwrap(); all.iter().map(|b| *b as u32).sum() }
")

(defmacro with-ships ((near far) &body body)
  "BODY with two ends of one connection: NEAR a socket that Lisp made, and FAR
what Rust's listener accepted."
  (let ((quay (gensym "QUAY")))
    `(let ((,quay (rust:ok-value (quay)))
           (,near (make-instance 'sb-bsd-sockets:inet-socket :type :stream :protocol :tcp)))
       (unwind-protect
            (progn
              (sb-bsd-sockets:socket-connect ,near #(127 0 0 1) (berth ,quay))
              (let ((,far (rust:ok-value (next-ship ,quay))))
                (unwind-protect (progn ,@body)
                  (sb-bsd-sockets:socket-close ,far))))
         (sb-bsd-sockets:socket-close ,near)
         (sb-bsd-sockets:socket-close ,quay)))))

(check "a TcpStream and a TcpListener are sockets of SBCL's"
       (with-ships (near far)
         (list (typep far 'sb-bsd-sockets:inet-socket)
               (= (nth-value 1 (sb-bsd-sockets:socket-peername far))
                  (nth-value 1 (sb-bsd-sockets:socket-name near)))))
       '(t t))
(check "a socket that Lisp made is read and written by Rust"
       (with-ships (near far)
         (list (rust:ok-p (signal near (format nil "flag é~%")))
               (rust:ok-value (answer far))
               (rust:ok-p (signal far (format nil "seen~%")))
               (rust:ok-value (answer near))))
       (list t (format nil "flag é~%") t (format nil "seen~%")))
(check "Lisp reads and writes a TcpStream through a stream that it makes of it"
       (with-ships (near far)
         (let ((lines (sb-bsd-sockets:socket-make-stream far :input t :output t :element-type 'character
                                                             :external-format :utf-8 :buffering :line)))
           (signal near (format nil "two~%"))
           (list (read-line lines)
                 (progn (write-line "three" lines) (finish-output lines) (rust:ok-value (answer near))))))
       (list "two" (format nil "three~%")))
(check "such a stream is something that Rust reads from as well"
       (with-ships (near far)
         (signal near "ab")
         (sb-bsd-sockets:socket-shutdown near :direction :output)
         (sum-of (sb-bsd-sockets:socket-make-stream far :input t :element-type '(unsigned-byte 8))))
       (+ 97 98))
(check "a TcpStream that Rust drops is closed, whoever made it"
       (with-ships (near far)
         (let-go near)
         (list (sb-bsd-sockets:socket-open-p near) (rust:ok-value (answer far))))
       '(nil ""))
(check "one that Lisp has closed fails as a bad descriptor does"
       (with-ships (near far)
         (sb-bsd-sockets:socket-close near)
         (let ((result (signal near "x")))
           (list (rust:err-p result) (princ-to-string (rust:err-value result)))))
       '(t "Bad file descriptor (os error 9)"))
(check "an address is shown to Lisp as Rust shows it"
       (with-ships (near far)
         (list (princ-to-string (home))
               (string= (princ-to-string (rust:ok-value (far-end far)))
                        (format nil "127.0.0.1:~D" (nth-value 1 (sb-bsd-sockets:socket-name near))))))
       '("127.0.0.1" t))
(check "nobody there is an Err that says so"
       (let ((result (hail-port 1)))
         (list (rust:err-p result) (kind-of (rust:err-value result))))
       '(t :connection-refused))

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
       "error[E0599]: the method `or_default` exists for enum `std::collections::hash_map::Entry<'_, u8, Hull>`, but its trait bounds were not satisfied")
(rust:rust "
use std::collections::HashMap;
use std::hash::{BuildHasherDefault, Hasher};

#[derive(Default)]
struct Summing(u64);

impl Hasher for Summing {
    fn finish(&self) -> u64 { self.0 }
    fn write(&mut self, bytes: &[u8]) { for byte in bytes { self.0 += *byte as u64; } }
}

fn hoarded() -> HashMap<String, u32, BuildHasherDefault<Summing>> {
    [(\"tar\", 3), (\"rat\", 4), (\"rope\", 40)].map(|(name, n)| (name.to_string(), n)).into_iter().collect()
}

fn topped_up(held: &mut HashMap<String, u32, BuildHasherDefault<Summing>>, name: &str) -> u32 {
    *held.entry(name.to_string()).and_modify(|n| *n += 1).or_insert(0)
}
")
(check "a map that hashes in the program's own way is a hash table as well, for Lisp to read and to change"
       (let ((held (hoarded)))
         (setf (gethash "art" held) 9)
         (remhash "rope" held)
         (list (hash-table-count held) (gethash "tar" held) (gethash "rat" held)
               (topped-up held "art") (topped-up held "tar") (topped-up held "rope")))
       '(3 3 4 10 4 0))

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
       "error[E0277]: the trait bound `Rc<Wick>: Lit` is not satisfied")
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
(check "one that is not text is a NotUnicode around the bytes of it, and PRINC shows what {} does"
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
             "environment variable was not valid unicode: \"q\\xFFy\""
             "#<NotUnicode(\"q\\xFFy\")>"))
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
               (typep (rust:rc-value bell) 'clrust.runtime::lock-cell)))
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
       "error[E0277]: `LazyCell<{integer}>` doesn't implement `std::fmt::Display`")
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

;;; An item that a block declares is the block's own: its name means it in the
;;; block, and outside the block whatever else the name means there. It is kept in
;;; the module around the function all the same, under a name that says whose it is.
(check "a function's own item is not the module's of that name"
       (rust:eval "fn lead() -> u8 { 1 }
                   fn sound() -> u8 { fn lead() -> u8 { 2 } lead() }
                   lead() * 10 + sound()"
                  :package "OWN-ITEMS")
       12)
(check "whichever of the two comes first"
       (rust:eval "fn sound() -> u8 { fn lead() -> u8 { 2 } lead() }
                   fn lead() -> u8 { 1 }
                   lead() * 10 + sound()"
                  :package "OWN-ITEMS-FIRST")
       12)
(check "nor is it the one that another function declares"
       (rust:eval "fn port() -> u8 { const LIMIT: u8 = 3; LIMIT }
                   fn starboard() -> u8 { const LIMIT: u8 = 30; LIMIT }
                   port() + starboard()"
                  :package "OWN-ITEMS-EACH")
       33)
(check "nor is a type the type of another block"
       (rust:eval "fn lamps() -> u8 {
                       let one = { struct Lamp(u8); Lamp(1).0 };
                       let two = { struct Lamp(u8, u8); Lamp(1, 2).1 };
                       one + two
                   }
                   lamps()"
                  :package "OWN-ITEMS-BLOCKS")
       3)
(check "Lisp knows each by its name and what it is in"
       (progn
         (rust:eval "struct Kettle;
                     impl Kettle { fn boil(&self) -> u32 { const HEAT: u32 = 100; fn steam() -> u32 { HEAT / 4 } steam() } }
                     trait Pour { fn pour(&self) -> u32; }
                     impl Pour for Kettle { fn pour(&self) -> u32 { fn steam() -> u32 { 7 } steam() } }
                     fn lamps() -> u8 {
                         let one = { fn lit() -> u8 { 1 } lit() };
                         let two = { fn lit() -> u8 { 2 } lit() };
                         one + two
                     }"
                    :package "OWN-ITEMS-NAMED")
         (flet ((there (name) (find-symbol name "OWN-ITEMS-NAMED")))
           (list (funcall (there "STEAM#KETTLE.BOIL"))
                 (symbol-value (there "+HEAT#KETTLE.BOIL+"))
                 (funcall (there "STEAM#KETTLE~POUR.POUR"))
                 (funcall (there "LIT#LAMPS"))
                 (funcall (there "LIT#LAMPS#2"))
                 (there "STEAM")
                 (there "LIT"))))
       '(25 100 7 1 2 nil nil))
(check "a function compiled again has its own items again, and another function's are as they were"
       (progn
         (rust:eval "fn port() -> u8 { const LIMIT: u8 = 3; fn half(n: u8) -> u8 { n / 2 } LIMIT + half(LIMIT) }"
                    :package "OWN-ITEMS-AGAIN")
         (rust:eval "fn starboard() -> u8 { const LIMIT: u8 = 30; fn half(n: u8) -> u8 { n / 3 } LIMIT + half(LIMIT) }"
                    :package "OWN-ITEMS-AGAIN")
         (let ((before (rust:eval "(port(), starboard())" :package "OWN-ITEMS-AGAIN")))
           (rust:eval "fn port() -> u8 { const LIMIT: u8 = 8; fn half(n: u8) -> u8 { n / 4 } LIMIT + half(LIMIT) }"
                      :package "OWN-ITEMS-AGAIN")
           (list before (rust:eval "(port(), starboard())" :package "OWN-ITEMS-AGAIN"))))
       '(#(4 40) #(10 40)))
(check "what a block declares is not known outside the block"
       (list (compile-error "fn port() -> u8 { const LIMIT: u8 = 3; LIMIT }
                             fn starboard() -> u8 { LIMIT }")
             (compile-error "fn lamps() -> u8 { let one = { const LIMIT: u8 = 3; LIMIT }; one + LIMIT }")
             (compile-error "fn lamps() -> u8 { let one = { struct Lamp(u8); Lamp(1).0 }; one + Lamp(2).0 }")
             (compile-error "fn sound() -> u8 { fn lead() -> u8 { 2 } lead() }
                             fn echo() -> u8 { lead() }"))
       '("error[E0425]: cannot find value `LIMIT` in this scope"
         "error[E0425]: cannot find value `LIMIT` in this scope"
         "error[E0425]: cannot find function `Lamp` in this scope"
         "error[E0425]: cannot find function `lead` in this scope"))
(check "and it is what the name means there, whatever the module has of that name"
       (list (compile-error "const LIMIT: u8 = 3;
                             fn port() -> u8 { const LIMIT: u16 = 300; let small: u8 = LIMIT; small }")
             (compile-error "fn dimmed() -> u8 { struct Lamp(u8); Lamp(1).0 }
                             fn lamps() -> u8 { struct Lamp { lit: bool } Lamp(1).0 }")
             (compile-error "fn lead(n: u8) -> u8 { n }
                             fn sound() -> u8 { fn lead() -> u8 { 2 } lead(1) }"))
       '("error: mismatched types: expected `u8`, found `u16`"
         "error: `Lamp` is not a tuple struct; build it with `Lamp { .. }`"
         "error: function `lead` takes 0 arguments but 1 was supplied"))
(check "a block declares a name once"
       (list (compile-error "fn port() -> u8 { const LIMIT: u8 = 3; const LIMIT: u8 = 4; LIMIT }")
             (compile-error "fn port() -> u8 { const LIMIT: u8 = 3; static LIMIT: u8 = 4; LIMIT }")
             (compile-error "fn lamps() -> u8 { struct Lamp(u8); fn Lamp(n: u8) -> u8 { n } 1 }")
             (compile-error "fn lamps() -> u8 { struct Lamp; enum Lamp { Lit } 1 }"))
       '("error: the name `LIMIT` is defined multiple times"
         "error: the name `LIMIT` is defined multiple times"
         "error: the name `Lamp` is defined multiple times"
         "error: the name `Lamp` is defined multiple times"))
(check "a struct with named fields and a constant of its name are two things, as a type and a value are"
       (rust:eval "fn lamps() -> u8 { struct Lamp { lit: u8 } const Lamp: u8 = 2; Lamp { lit: 5 }.lit + Lamp }
                   lamps()"
                  :package "OWN-ITEMS-SPACES")
       7)
(check "a function's own item cannot use what the function has at run time"
       (compile-error "fn sound(pitch: u8) -> u8 { fn lead() -> u8 { pitch } lead() }")
       "error[E0425]: cannot find value `pitch` in this scope")

;;; A module that a function declares is kept in the module around the function by
;;; the name that it was written with. Where that would make one name two things, the
;;; program is refused, though Rust would have it: it is not given the wrong one.
(defparameter *twice-over*
  "error: `~A` is declared more than once in this module, counting what the modules of its functions declare: here a module that a function declares is kept in the module around the function, where a name is one thing")
(check "the modules of two functions are one module where they have one name"
       (compile-error "fn port() -> u8 { mod lamps { pub const LIT: u8 = 1; } lamps::LIT }
                       fn starboard() -> u8 { mod lamps { pub const LIT: u8 = 2; } lamps::LIT }")
       (format nil *twice-over* "LIT"))
(check "where each declares the same thing, it is that"
       (rust:eval "fn fore() -> u8 { mod lights { pub fn lit() -> u8 { 2 } pub const MAST: u8 = 1; } lights::lit() + lights::MAST }
                   fn aft() -> u8 { mod lights { pub fn lit() -> u8 { 2 } pub const MAST: u8 = 1; } lights::lit() * 4 + lights::MAST }
                   fore() * 10 + aft()"
                  :package "LIT-TWICE")
       39)

;;; A name that Rust knows with no `use`, a trait of the prelude, is not said to be
;;; out of scope where it is only that nothing is known here of what the path means:
;;; that would be to say what rustc says of a program that it refuses.
(check "a path through a trait of the prelude that is not known here is not said to be out of scope"
       (compile-error "fn told(count: &dyn Fn(u8) -> u8) -> u8 { AsyncFn::call(count, (1,)) }")
       "error: the standard library's `std::ops::AsyncFn` is not supported")
(check "and one that is known is the function that it names, handed over"
       (rust:eval "fn labels(counts: &[u32]) -> Vec<String> { counts.iter().map(ToString::to_string).collect() }
                   labels(&[1, 22, 333]).concat().len()"
                  :package "HANDED-OVER")
       6)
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
       "error[E0599]: no associated function or constant named `from_millis` found for struct `Duration` in the current scope")
(check "nor a constant of it"
       (compile-error "mod galley {
                           pub struct Duration { pub watches: u32 }
                           pub fn for_ever() -> Duration { Duration::MAX }
                       }")
       "error[E0599]: no associated function or constant named `MAX` found for struct `Duration` in the current scope")
(check "and an Instant of the program's own cannot be asked the time"
       (compile-error "mod galley {
                           pub struct Instant;
                           pub fn cast_off() -> Instant { Instant::now() }
                       }")
       "error[E0599]: no associated function or constant named `now` found for struct `Instant` in the current scope")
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

;; compile_error! among the items of a program that is in a file: of a name
;; that nothing is found for beside it nothing is said, and in a module of its
;; own what a name means is known
(check "in a file, compile_error! among the items leaves the names beside it in doubt, and no others"
       (let ((said (load-error (write-text "lee.rs"
                                           "compile_error!(\"no charts aboard\");"
                                           "pub fn course() -> u32 { bearing + 5 }"
                                           "pub mod plot { pub fn fix() -> u32 { sextant } }")
                               "LEE")))
         (loop for line in (uiop:split-string said :separator '(#\Newline))
               when (uiop:string-prefix-p "error" line)
                 collect line))
       '("error: no charts aboard"
         "error[E0425]: cannot find value `sextant` in this scope"))
(check "and what was left in doubt then is in no doubt the next time that something is compiled"
       (headlines (load-error (write-text "weather.rs"
                                          "pub fn course() -> u32 { bearing + no_such_log!() }")
                              "WEATHER"))
       '("error[E0425]: cannot find value `bearing` in this scope"
         "error: cannot find macro `no_such_log` in this scope"))

;; what a macro of another file wrote has its place in that file, and what is
;; wrong with what was made of it is said of the file that it was written into
(write-text "chandlery.rs"
            "macro_rules! shackled {" "    () => {" "        no_such_shackle + 1" "    };" "}")
(check "what is wrong with what a macro of another file wrote is said where the macro is called"
       (let ((said (load-error (write-text "berth.rs"
                                           "#[macro_use]" "mod chandlery;" ""
                                           "pub fn fitted() -> u32 {" "    let spare = 2;"
                                           "    spare + shackled!()" "}")
                               "BERTH")))
         (list (headlines said)
               (and (search (format nil "--> ~A:6:13~%" (namestring (scratch "berth.rs"))) said) t)
               (and (search (format nil " 6 |     spare + shackled!()~%") said) t)
               ;; (which is the call: there is no more to say of that)
               (search "in this macro invocation" said)))
       '(("error[E0425]: cannot find value `no_such_shackle` in this scope") t t nil))

;; what is wrong with what such a macro wrote as it stands is said of the
;; macro's own file: and the call that it was written for is shown, with the
;; file that the call is in
(write-text "ropewalk.rs"
            "macro_rules! whipped {" "    () => {" "        4 + $twine" "    };" "}")
(check "the call of a macro of another file is shown, with the file that the call is in"
       (let ((said (load-error (write-text "splicing.rs"
                                           "#[macro_use]" "mod ropewalk;" ""
                                           "pub fn served() -> u32 {" "    whipped!()" "}")
                               "SPLICING")))
         (list (headlines said)
               (and (search (format nil "--> ~A:3:13~%" (namestring (scratch "ropewalk.rs"))) said) t)
               (and (search (format nil " 5 |     whipped!()~%   |     - in this macro invocation, in ~A"
                                    (namestring (scratch "splicing.rs")))
                            said)
                    t)))
       '(("error: cannot find macro parameter `$twine` in this scope") t t))

;; types that do not fit, in what a macro wrote: clrust says that in words of
;; its own, and says it for each call of the macro, as it says the rest
(check "what is wrong with the types of what a macro wrote is said for each call of the macro"
       (compile-errors "macro_rules! misrated { () => { { let rate: u32 = \"able\"; rate } }; }
                        fn fore() -> u32 { misrated!() }
                        fn aft() -> u32 { misrated!() }")
       '("error: mismatched types: expected `u32`, found `&str`"
         "error: mismatched types: expected `u32`, found `&str`"))

;; the name of a macro and its `!` with no brackets after them, in the
;; program's own text: of which clrust says the first, wherever it stands
(check "a macro's name and `!` are to be followed by brackets, wherever a call can stand"
       (flet ((said (text)
                (compile-error (format nil "macro_rules! hove { ($n:expr) => { $n }; } ~A" text))))
         (list (said "fn short() { hove! 3; }")
               (said "fn stay() { let cable: hove! u8 = 4; }")
               (said "fn peak() { let hove! anchor = 5; }")
               (said "fn apeak() -> u8 { crate::hove! 6 }")
               (said "fn aweigh() -> u8 { (hove!) }")
               (said "hove! 7;")
               (said "struct Capstan; impl Capstan { hove! 8; }")
               (said "trait Windlass { hove! 9; }")))
       '("error: expected one of `(`, `[`, or `{`, found `3`"
         "error: expected one of `(`, `[`, or `{`, found `u8`"
         "error: expected one of `(`, `[`, or `{`, found `anchor`"
         "error: expected one of `(`, `[`, or `{`, found `6`"
         "error: expected one of `(`, `[`, or `{`, found `)`"
         "error: expected one of `(`, `[`, or `{`, found `7`"
         "error: expected one of `(`, `[`, or `{`, found `8`"
         "error: expected one of `(`, `[`, or `{`, found `9`"))
;; (the same among the items of a file, which the prompt would read as a
;; statement: at the root of it, by a path, and in a module)
(check "and where an item can stand in a file"
       (flet ((said (name &rest lines)
                (let ((said (load-error (apply #'write-text name
                                               "macro_rules! hove { () => { fn hove_short() {} }; }"
                                               lines)
                                        "HOVE-IN-A-FILE")))
                  (and (stringp said)
                       (list (first (headlines said))
                             (let ((arrow (search ".rs:" said)))
                               (subseq said (+ arrow 4) (position #\Newline said :start arrow))))))))
         (list (said "hove-root.rs" "hove! 7" "fn kedge() {}")
               (said "hove-path.rs" "crate::hove! 7" "fn kedge() {}")
               (said "hove-module.rs" "mod deck {" "    hove! 7" "}")))
       '(("error: expected one of `(`, `[`, or `{`, found `7`" "2:7")
         ("error: expected one of `(`, `[`, or `{`, found `7`" "2:14")
         ("error: expected one of `(`, `[`, or `{`, found `7`" "3:11")))
(check "nor are types to follow a macro's name: of two lots of them, the first is pointed at"
       (let ((said (handler-case
                       (progn (rust:eval "macro_rules! hove { ($n:expr) => { $n }; } fn two() -> u8 { fleet::<u8>::hove::<u16>!(5) }"
                                         :package :clrust-interop-test)
                              :compiled)
                     (rust:rust-compile-error (e) (princ-to-string e)))))
         (list (headlines said) (and (search (format nil "--> 1:68~%") said) t)))
       '(("error: generic arguments in macro path") t))
;; a keyword where a pattern is to stand: a word, so rustc says that it is
;; not one that will do for a name; of anything else, that it is no pattern
(check "a keyword where a pattern is to stand is no name, and a mark there is no pattern"
       (list (compile-error "fn capstan() { let fn = 1; }")
             (compile-error "fn capstan(match: u8) {}")
             (compile-error "fn capstan() -> u8 { match 1 { as => 0, _ => 1 } }")
             (compile-error "fn capstan() { let (pawl, while) = (1, 2); }")
             (compile-error "fn capstan() { if let Some(fn) = Some(1) {} }")
             (compile-error "fn capstan() { for fn in 0..2 {} }")
             (compile-error "fn capstan() { let bar = |fn| 1; }")
             (compile-error "macro_rules! shipped { () => { let fn = 1; }; } fn capstan() { shipped!(); }")
             (compile-error "fn capstan() { let + = 1; }")
             ;; (nor is what follows a `-` that is no number)
             (compile-error "fn capstan() { let -fn = 1; }"))
       '("error: expected identifier, found keyword `fn`"
         "error: expected identifier, found keyword `match`"
         "error: expected identifier, found keyword `as`"
         "error: expected identifier, found keyword `while`"
         "error: expected identifier, found keyword `fn`"
         "error: expected identifier, found keyword `fn`"
         "error: expected identifier, found keyword `fn`"
         "error: expected identifier, found keyword `fn`"
         "error: expected pattern, found `+`"
         "error: expected pattern, found keyword `fn`"))

;; what one macro matched as a token tree and wrote for another is pointed at
;; where it came from, the first time that it is written (see
;; tests/refuse/handed_on_wrongly.rs): and a text that is compiled again is
;; read as it was the first time, though it be the same string
(check "a token that a macro handed on is found where it was, however often its text is compiled"
       (let ((text (format nil "macro_rules! landed { ($fare:ident) => { 0 }; }~@
                                macro_rules! ferried { ($load:tt) => { landed!($load) }; }~@
                                fn crossing() -> u8 { ferried!(7) }")))
         (flet ((place ()
                  (handler-case (progn (rust:eval text :package :clrust-interop-test) :compiled)
                    (rust:rust-compile-error (e)
                      (let* ((said (princ-to-string e))
                             (arrow (search "--> " said)))
                        (list (first (headlines said))
                              (subseq said arrow (position #\Newline said :start arrow))))))))
           (list (place) (place) (place))))
       '(("error: no rules expected `7`" "--> 3:32")
         ("error: no rules expected `7`" "--> 3:32")
         ("error: no rules expected `7`" "--> 3:32")))
;; (and the second time that it is written, it is where the `$name` is that
;; it is written for: see tests/refuse/handed_on_twice.rs. That is where its
;; type is wrong, too, which clrust says in words of its own.)
(check "a token that a macro handed on is where the second macro wrote it, for its type as well"
       (let ((said (handler-case
                       (progn (rust:eval (format nil "macro_rules! tared { ($pan:tt) => { { let grains: u8 = $pan; grains } }; }~@
                                                      macro_rules! trimmed_off { ($pan:tt) => { tared!($pan) }; }~@
                                                      fn assay() -> u8 { trimmed_off!(\"brass\") }")
                                         :package :clrust-interop-test)
                              :compiled)
                     (rust:rust-compile-error (e) (princ-to-string e)))))
         (list (headlines said)
               (and (search (format nil "--> 1:56~%") said) t)
               ;; (it is the program's token, and no macro's: no call is said)
               (search "in this macro invocation" said)))
       '(("error: mismatched types: expected `u8`, found `&str`") t nil))
;; (`macro_rules` is a word like another where no `!` follows it: a name,
;; which where an item was to begin can only be the path of a macro)
(check "the word `macro_rules` alone defines nothing"
       (list (compile-error "struct Capstan; impl Capstan { macro_rules }")
             (compile-error "trait Windlass { macro_rules; }"))
       '("error: expected one of `!` or `::`, found `}`"
         "error: expected one of `!` or `::`, found `;`"))
;; A repetition with no separator, of what may be nothing, can be gone round
;; without end and no token taken. rustc refuses the plainest of those where
;; the macro is defined, and never comes back from a call of the rest: here
;; such a call is refused, whatever other rules the macro has.
(check "a call that would go round a repetition of nothing without end is refused"
       (list (compile-error "macro_rules! sifted { ($($() ; +)* $grain:tt) => { 1 }; } fn riddle() -> u8 { sifted!(chaff) }")
             (compile-error "macro_rules! sifted { ($($() ; +)+ $grain:tt) => { 1 }; ($grain:tt) => { 2 }; } fn riddle() -> u8 { sifted!(chaff) }")
             ;; (one that takes a token each time round is no such thing)
             (handler-case
                 (progn (rust:eval "macro_rules! sieved { ($($($grain:ident)? ;)* $last:literal) => { 3 }; } fn screen() -> u8 { sieved!(; husk ; ; 7) }"
                                   :package :clrust-interop-test)
                        (funcall (intern "SCREEN" :clrust-interop-test)))
               (rust:rust-compile-error (e) (princ-to-string e))))
       '("error: a repetition in the pattern of `sifted` matches nothing, without end"
         "error: a repetition in the pattern of `sifted` matches nothing, without end"
         3))
;; A name where an item was to begin, in a file's own text: rustc's words for
;; it and rustc's place, as in tests/refuse/no_item_begins.rs, where macros
;; write the like. With `<`, `(` or `{` after the name it is an item whose
;; first word was left out; otherwise the path of a macro, to be called.
(check "a name that begins no item, in a file: the word that was left out, or what a macro's path wants"
       (let ((files 0))
         (flet ((said (&rest lines)
                  (let ((said (load-error (apply #'write-text (format nil "binnacle-~D.rs" (incf files))
                                                 "fn lubber() {}" lines)
                                          "BINNACLE")))
                    (and (stringp said)
                         (list (headlines said)
                               (let ((arrow (search ".rs:" said)))
                                 (subseq said (+ arrow 4) (position #\Newline said :start arrow))))))))
           (list (said "gauge<u8> needle;")
                 (said "gauge::<u8> needle;")
                 (said "pub gauge();")
                 (said "pub(crate) gauge() {}")
                 (said "const gauge(&self) {}")
                 (said "gauge { dial: u8 }")
                 (said "gauge { Dial, Needle }")
                 (said "macro_rules pawl { () => {}; }")
                 (said "self() {}")
                 (said "struct Deck; impl Deck { pub gauge(&self) {} }")
                 (said "trait Deck { gauge(&self) -> u8; }")
                 (said "struct Deck; impl Deck { ::gauge needle; }")
                 ;; (a keyword is a word, after `macro_rules`: and no name, in a path)
                 (said "macro_rules fn { () => {}; }")
                 (said "gauge::fn needle;")
                 ;; (after a bare `pub`, a name that is not such an item is none:
                 ;; nor is anything else, in an `impl` or in a trait as well)
                 (said "pub gauge needle;")
                 (said "struct Deck; impl Deck { pub gauge needle; }")
                 (said "trait Deck { pub gauge needle; }")
                 (said "struct Deck; impl Deck { pub 7 }")
                 (said "trait Deck { pub 7 }")
                 (said "trait Deck { pub gauge(&self); }")
                 ;; (`macro_rules` and a word lack a `!`, whatever stands before
                 ;; them: but the word `macro_rules` alone is a name like any other)
                 (said "pub macro_rules pawl { () => {}; }")
                 (said "struct Deck; impl Deck { pub macro_rules pawl { () => {}; } }")
                 (said "pub macro_rules;")
                 ;; (where statements are, a `pub` is in front of an item or
                 ;; of none: and then rustc reads on, for an expression)
                 (said "fn work() { pub let lehr = 1; }")
                 (said "fn work() { pub }")
                 (said "fn work() { pub gauge needle; }")
                 ;; (and there too `macro_rules` and a word lack a `!`)
                 (said "fn work() { macro_rules pawl { () => {}; } }")
                 (said "fn work() { pub macro_rules pawl { () => {}; } }")
                 ;; (what a macro matched as more than a token is the last
                 ;; thing it wrote where its `$name` stands, if it wrote no more)
                 (said "macro_rules! unless { ($c:expr) => { if $c }; } fn firing() { unless!(true) }")
                 ;; (the `>` that ends the types is looked for no further
                 ;; than the bracket that all this is in)
                 (said "mod deck { gauge<u8 } fn after<T>() {}"))))
       '((("error: missing `fn` or `struct` for function or struct definition") "2:1")
         (("error: expected identifier, found `<`") "2:8")
         (("error: missing `struct` for struct definition") "2:1")
         (("error: missing `fn` for function definition") "2:12")
         (("error: missing `fn` for method definition") "2:7")
         (("error: missing `struct` for struct definition") "2:1")
         (("error: missing `enum` for enum definition") "2:1")
         (("error: expected `!` after `macro_rules`") "2:1")
         (("error: expected identifier, found keyword `self`") "2:1")
         (("error: missing `fn` for method definition") "2:26")
         (("error: missing `fn` for method definition") "2:14")
         (("error: expected one of `!` or `::`, found `needle`") "2:34")
         (("error: expected `!` after `macro_rules`") "2:1")
         (("error: expected identifier, found keyword `fn`") "2:8")
         (("error: visibility `pub` is not followed by an item") "2:1")
         (("error: visibility `pub` is not followed by an item") "2:26")
         (("error: visibility `pub` is not followed by an item") "2:14")
         (("error: visibility `pub` is not followed by an item") "2:26")
         (("error: visibility `pub` is not followed by an item") "2:14")
         (("error: missing `struct` for struct definition") "2:14")
         (("error: expected `!` after `macro_rules`") "2:5")
         (("error: expected `!` after `macro_rules`") "2:30")
         (("error: visibility `pub` is not followed by an item") "2:1")
         (("error: visibility `pub` is not followed by an item"
           "error: expected expression, found `let` statement")
          "2:13")
         (("error: visibility `pub` is not followed by an item"
           "error: expected expression, found `}`")
          "2:13")
         ;; (of what comes after the name rustc lists all that could have)
         (("error: visibility `pub` is not followed by an item"
           "error: expected `;`, found `needle`")
          "2:13")
         (("error: expected `!` after `macro_rules`") "2:13")
         (("error: expected `!` after `macro_rules`") "2:17")
         (("error: expected `{`, found end of macro expansion") "2:41")
         (("error: missing `fn` or `struct` for function or struct definition") "2:12")))
;; (A word that Rust keeps for itself is no such name, even where `(` follows
;; it: it is refused as a name. What stands after `unsafe` or before `fn` is
;; not looked at in this way, and only a function is taken for one that is
;; `const`: of those clrust says what it says of anything that begins no
;; item. And a bracket among the types that nothing closes is said first.)
;; (`union` and a name are a union, which there is none of here: that is
;; said in clrust's own words, and not of the name. Anywhere else `union` is
;; a name like any other.)
(check "a union is refused as one, and `union` is a name where it is not followed by one"
       (list (compile-error "mod deck { union Tally { whole: u32, parts: [u8; 4] } }")
             (compile-error "mod deck { pub(crate) union Tally { whole: u32 } }")
             (compile-error "fn work() { union Tally { whole: u32 } }")
             (rust:eval "fn union(port: u8, starboard: u8) -> u8 { port | starboard }
                         fn joined() -> u8 { let union = union(5, 2); union + 1 }
                         joined()"
                        :package :clrust-interop-test))
       '("error: unions are not supported: a value here is of the type that it was made with"
         "error: unions are not supported: a value here is of the type that it was made with"
         "error: unions are not supported: a value here is of the type that it was made with"
         8))
(check "what is not a name of the program's own is not taken for an item whose first word was left out"
       (list (compile-error "mod deck { const abstract() {} }")
             (compile-error "mod deck { unsafe gauge() {} }")
             (compile-error "mod deck { async gauge() {} }")
             (compile-error "mod deck { const gauge {} }")
             (compile-error "mod deck { gauge<("))
       '("error: expected identifier, found reserved keyword `abstract`"
         "error: expected an item (fn, struct, enum, impl, ...), found keyword `unsafe`"
         "error: expected an item (fn, struct, enum, impl, ...), found keyword `async`"
         "error: expected `:`, found `{`"
         "error: this file contains an unclosed delimiter"))
;; (A call that is all there, by a path that leads to no macro here, is
;; refused in clrust's own words, as it is in an expression: and what
;; follows it is read. What a macro is given as an item is read twice, and
;; it is said once.)
(check "a macro called by a longer path where an item was to begin is refused, and the reading goes on"
       (list (compile-errors "mod hold { deck::heave!(); fn kedge() {} fleet::deck::heave! { 7 } fn warp() -> u8 { no_such_warp } }")
             (compile-errors "struct Deck; impl Deck { deck::heave!(); fn kedge(&self) -> u8 { no_such_kedge } }")
             (compile-errors "trait Deck { std::pin::pin![7]; fn kedge(&self); deck::heave!(); }")
             (compile-errors "macro_rules! stowed { ($i:item) => { $i }; } mod hold { stowed!(deck::heave!();); }")
             ;; (and not at all, if the rule that tried it as an item is not
             ;; the one that the call matches)
             (handler-case
                 (progn (rust:eval "macro_rules! lashed { ($i:item nope) => { 1 }; ($($t:tt)*) => { 2 }; } fn hold() -> u8 { lashed!(deck::heave!(); other) }"
                                   :package :clrust-interop-test)
                        (funcall (intern "HOLD" :clrust-interop-test)))
               (rust:rust-compile-error (e) (princ-to-string e))))
       '(("error[E0433]: cannot find `heave` in `deck`"
          "error[E0433]: cannot find `heave` in `deck`"
          "error[E0425]: cannot find value `no_such_warp` in this scope")
         ("error[E0433]: cannot find `heave` in `deck`"
          "error[E0425]: cannot find value `no_such_kedge` in this scope")
         ("error: the standard library's `std::pin::pin!` is not supported"
          "error[E0433]: cannot find `heave` in `deck`")
         ("error[E0433]: cannot find `heave` in `deck`")
         2))
;; (What rustc says of a `pub` in front of a macro it says as it reads, and
;; goes on: so that is said with whatever the reading stops at after it. A
;; `pub` on what a trait holds is found later, by a reader that got to the
;; end: what the reading stops at is said without it, and so is a call that
;; fits no rule of its macro.)
(check "what is said of a `pub` on a macro is said with what stops the reading after it"
       (list (compile-errors "fn work() { pub gauge! needle; }")
             (compile-errors "struct Deck; impl Deck { pub macro_rules! heave { () => {}; } }")
             (compile-errors "trait Deck { pub(crate) macro_rules! heave { () => {}; } }")
             (compile-errors "macro_rules! paid { () => {}; } mod hold { pub paid!(); gauge needle; }")
             (compile-errors "struct Deck; impl Deck { pub deck::heave!(); }")
             (compile-errors "trait Deck { pub fn heave(&self); } mod hold { gauge needle; }")
             (compile-errors "macro_rules! paid { () => {}; } trait Deck { pub fn heave(&self); } fn kedge() { paid!(7) }"))
       '(("error: visibility `pub` is not followed by an item"
          "error: expected one of `(`, `[`, or `{`, found `needle`")
         ("error: can't qualify macro_rules invocation with `pub`"
          "error: macro definition is not supported in `trait`s or `impl`s")
         ("error: can't qualify macro_rules invocation with `pub(crate)`"
          "error: macro definition is not supported in `trait`s or `impl`s")
         ("error: can't qualify macro invocation with `pub`"
          "error: expected one of `!` or `::`, found `needle`")
         ("error: can't qualify macro invocation with `pub`"
          "error[E0433]: cannot find `heave` in `deck`")
         ("error: expected one of `!` or `::`, found `needle`")
         ("error: no rules expected `7`")))
;; (Attributes in front of a `vis` that matched nothing are an item's, as
;; they are in front of any `vis`: what comes after is said to be no item.)
(check "attributes and a `vis` that matched nothing are in front of an item, where statements are"
       (list (rust:eval "macro_rules! noted { ($(#[$note:meta])* $reach:vis, $($pane:tt)*) => { $(#[$note])* $reach $($pane)* }; }
                         fn tallied() -> u8 { noted!(#[derive(Clone, Copy)], struct Notch(u8);); let cut = Notch(3); let again = cut; cut.0 + again.0 }
                         tallied()"
                        :package :clrust-interop-test)
             (compile-error "macro_rules! noted { ($(#[$note:meta])* $reach:vis, $($pane:tt)*) => { $(#[$note])* $reach $($pane)* }; }
                             fn tallied() { noted!(#[allow(unused)], 7;); }"))
       '(6 "error: expected an item (fn, struct, enum, impl, ...), found `7`"))
;; rustc reads the path that a statement begins with as it reads a name
;; there, so a `!` after it calls a macro: and one that has no brackets
;; after it is a call cut short. Anywhere else in an expression such a path
;; is whole and calls nothing: after a `=` or an operator, in what another
;; macro wrote as an expression, and after what says who may name an item,
;; though it be nothing, for there rustc reads on for an expression. (Of the
;; `!` rustc then lists what could have come next, and clrust names one of
;; them.) A name is the name of a macro there all the same.
(check "a path that a macro matched names a macro where a statement begins, and nowhere else"
       (let ((files 0))
         (flet ((said (&rest lines)
                  (let ((said (load-error (apply #'write-text (format nil "halyard-~D.rs" (incf files))
                                                 "fn lubber() {}" lines)
                                          "HALYARD")))
                    (and (stringp said)
                         (list (headlines said)
                               (let ((arrow (search ".rs:" said)))
                                 (subseq said (+ arrow 4) (position #\Newline said :start arrow))))))))
           (list
            (said "macro_rules! bent { ($n:expr) => { $n * 2 }; } macro_rules! rove { ($by:path, $n:expr) => { { let got = $by!($n); got } }; } fn work() -> u8 { rove!(bent, 4) }")
            (said "macro_rules! bent { ($n:expr) => { $n * 2 }; } macro_rules! rove { ($by:path, $n:expr) => { { - $by!($n) } }; } fn work() -> i8 { rove!(bent, 4) }")
            (said "macro_rules! bent { ($n:expr) => { $n * 2 }; } macro_rules! rove { ($by:path, $n:expr) => { { $by!($n) + $by!($n) } }; } fn work() -> u8 { rove!(bent, 4) }")
            (said "macro_rules! bent { ($n:expr) => { $n * 2 }; } macro_rules! rove { ($by:path, $n:expr) => { 1 + $by!($n) }; } fn work() -> u8 { rove!(bent, 4) }")
            (said "macro_rules! bent { ($n:expr) => { $n * 2 }; } macro_rules! inner { ($by:path, $n:expr) => { $by!($n) }; } macro_rules! rove { ($by:path, $n:expr) => { inner!($by, $n) + 1; }; } fn work() { rove!(bent, 4); }")
            (said "macro_rules! bent { ($n:expr) => { $n * 2 }; } macro_rules! rove { ($reach:vis, $by:path, $n:expr) => { { $reach $by!($n) + 1 } }; } fn work() -> u8 { rove!(, bent, 4) }")
            (said "macro_rules! bent { ($n:expr) => { $n * 2 }; } macro_rules! rove { ($reach:vis, $by:path, $n:expr) => { { $reach $by!($n); 1 } }; } fn work() -> u8 { rove!(, bent, 4) }")
            (said "macro_rules! bent { ($($t:tt)*) => { $($t)* }; } macro_rules! rove { ($by:path) => { pub $by!(let lee = 1;); }; } fn work() { rove!(bent); }")
            (said "macro_rules! bent { ($n:expr) => { $n * 2 }; } macro_rules! rove { ($by:path, $n:expr) => { { $by! $n } }; } fn work() -> u8 { rove!(bent, 4) }")
            (said "macro_rules! bent { ($n:expr) => { $n * 2 }; } macro_rules! rove { ($by:path, $n:expr) => { { $by! } }; } fn work() -> u8 { rove!(bent, 4) }")
            (rust:eval "macro_rules! bent { ($n:expr) => { $n * 2 }; } macro_rules! rove { ($reach:vis, $by:ident, $n:expr) => { { $reach $by!($n) + 1 } }; } fn work() -> u8 { rove!(, bent, 4) } work()"
                       :package :clrust-interop-test))))
       '((("error: expected `;`, found `!`") "2:108")
         (("error: expected `;`, found `!`") "2:100")
         (("error: expected `;`, found `!`") "2:109")
         (("error: macro expansion ignores `!` and any tokens following") "2:100")
         (("error: macro expansion ignores `!` and any tokens following") "2:97")
         (("error: expected `;`, found `!`") "2:117")
         (("error: expected `;`, found `!`") "2:117")
         (("error: visibility `pub` is not followed by an item" "error: expected `;`, found `!`") "2:86")
         (("error: expected one of `(`, `[`, or `{`, found `expr` metavariable") "2:100")
         (("error: expected one of `(`, `[`, or `{`, found `}`") "2:100")
         9))
;; A token that a macro of another file wrote a second time is where that
;; macro's `$name` is, in the other file: what cannot be read there is said of
;; that file. But what is found later, of a name or of a type, is said of the
;; file that the function is in (rustc says that of the other file too), and
;; so it is said where the token was written.
(write-text "slipway.rs"
            "macro_rules! tolled { ($fare:tt) => { { let toll: u8 = $fare; toll } }; }"
            "macro_rules! carried_over { ($fare:tt) => { tolled!($fare) }; }")
(check "a token handed on twice by the macros of another file: what cannot be read is said of that file"
       (let ((said (load-error (write-text "ferry.rs"
                                           "#[macro_use]" "mod slipway;" ""
                                           "pub fn crossing() -> u8 {" "    carried_over!(fn)" "}")
                               "FERRY")))
         (list (headlines said)
               (and (search (format nil "--> ~A:1:56~%" (namestring (scratch "slipway.rs"))) said) t)))
       '(("error: expected expression, found keyword `fn`") t))
(check "... and a name that nothing is known by is said where it was written"
       (let ((said (load-error (write-text "ferry.rs"
                                           "#[macro_use]" "mod slipway;" ""
                                           "pub fn crossing() -> u8 {" "    carried_over!(no_such_fare)" "}")
                               "FERRY")))
         (list (headlines said)
               (and (search (format nil "--> ~A:5:19~%" (namestring (scratch "ferry.rs"))) said) t)))
       '(("error[E0425]: cannot find value `no_such_fare` in this scope") t))
(check "and a macro is defined where an item or a statement can stand, and nowhere else"
       (list (compile-error "struct Capstan; impl Capstan { macro_rules! pawl { () => { 1 }; } }")
             (compile-error "trait Windlass { macro_rules! pawl { () => { 1 }; } }")
             (compile-error "fn bitts() { let turns: macro_rules! pawl { () => { u8 }; } = 1; }")
             (compile-error "fn bitts() { let macro_rules! pawl { () => { _ }; } = 1; }")
             (compile-error "fn bitts() { let turns = macro_rules! pawl { () => { 1 }; }; }"))
       '("error: macro definition is not supported in `trait`s or `impl`s"
         "error: macro definition is not supported in `trait`s or `impl`s"
         "error: expected one of `(`, `[`, or `{`, found `pawl`"
         "error: expected one of `(`, `[`, or `{`, found `pawl`"
         "error: expected one of `(`, `[`, or `{`, found `pawl`"))

;; a `$name` that no pattern has, after a statement that is not ended: here
;; rustc says what could have come there, and so does clrust, in fewer words
(check "after a statement that a macro wrote, a `$name` that no pattern has is said not to end it"
       (list (compile-error "macro_rules! tallied { () => { let knots = 4; knots $fathoms }; }
                             fn logged() { tallied!(); }")
             (compile-error "macro_rules! sounded_out { () => { 4 $fathoms }; }
                             fn cast() { sounded_out!(); }"))
       '("error: expected `;`, found `$`" "error: expected `;`, found `$`"))

(check "what is not read from a file has no files beside it"
       (compile-error "mod adrift; fn afloat() -> bool { true }")
       "error: `mod adrift;` is a module in a file of its own, which can only be found for a program that is in a file itself")
(check "nor one that #[path] could name"
       (compile-error "#[path = \"lee/shore.rs\"] mod windward; fn afloat() -> bool { true }")
       "error: `mod windward;` is a module in a file of its own, which can only be found for a program that is in a file itself")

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

;; examples/hold.rs is the program that docs/compiler-guide.md runs, tests and
;; builds: what the guide says of its tests has to stay true
(check "the tests of the compiler guide's example all pass: there are two"
       (first (tested (rust:test (merge-pathnames "../examples/hold.rs"
                                                  (or *load-truename* *default-pathname-defaults*))
                                 :package "HOLD-CHECK")))
       '(t 2 0 0 0))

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
;;; Numbers are worked on as the machine has them
;;;
;;; A number that Lisp does not know the type of is a pointer to a number, and
;;; arithmetic on it makes another: sixteen bytes for each f64, and more for a
;;; u64 that has its top bits set. So what a loop allocated says whether the
;;; types that the Rust gave were handed on to the Lisp compiler.

(defun bytes-made (thunk)
  "What calling THUNK allocated, in bytes."
  (let ((before (sb-ext:get-bytes-consed)))
    (funcall thunk)
    (- (sb-ext:get-bytes-consed) before)))

(defmacro makes-little (form)
  "FORM's value, and whether working it out allocated under a tenth of a megabyte."
  `(let* ((value nil)
          (made (bytes-made (lambda () (setf value ,form)))))
     (list value (if (< made 100000) :little made))))

(rust:rust "
const LEGS: u32 = 150_000;
const SLIP: f64 = 0.0625;

fn swung(gust: f64, turns: u32) -> f64 {
    let mut port = 0.5;
    let mut starboard = 0.25;
    let mut turn = 0;
    while turn < turns {
        let lean = port * 0.5 + starboard * 0.25;
        starboard = port - lean + gust;
        port = lean * 0.5 + starboard * 0.125;
        turn += 1;
    }
    port + starboard
}

fn churned(seed: u64, turns: u32) -> u64 {
    let mut x = seed;
    let mut turn = 0;
    while turn < turns {
        x = x.wrapping_mul(0xB5C1_7D3A_96E4_2F8B).rotate_left(23) ^ (x >> 31);
        x = x.wrapping_add(0xC000_0000_0000_0001) ^ (x << 7);
        turn += 1;
    }
    x
}

fn reckoned() -> f64 {
    let mut run = 0.0;
    let mut leg = 0;
    while leg < LEGS {
        run += SLIP * (leg as f64);
        leg += 1;
    }
    run
}

fn scored(marks: u64) -> u64 {
    let mut total: u64 = 0xFFFF_FFFF_0000_0000;
    let mut mark = 0;
    while mark < marks {
        total -= mark * 3;
        total += mark * 2 + 1;
        mark += 1;
    }
    total
}
")

(check "f64s in local variables that are worked out from one another are not boxed"
       (makes-little (swung 0.125d0 200000))
       '(0.15384615384615385d0 :little))
(check "u64 arithmetic that wraps, shifts and rotates makes no bignums"
       (makes-little (churned 77 200000))
       '(14926199539993901756 :little))
(check "a loop that reads consts makes nothing either"
       (makes-little (reckoned))
       '(703120312.5d0 :little))
(check "a const or a static is read as a number of its type, and a static is assigned to as a variable"
       ;; (a special variable may be given anything, for all the Lisp compiler
       ;; knows: so it is told, each time one is read)
       (let ((lisp (with-output-to-string (out)
                     (rust:expand "const LEGS: u32 = 150_000;
                                   const SLIP: f64 = 0.0625;
                                   static mut LOGGED: i64 = 0;
                                   fn reckoned() -> f64 {
                                       unsafe { LOGGED = LOGGED + 1; }
                                       SLIP * LEGS as f64
                                   }"
                                  :stream out))))
         (list (and (search "(the double-float +slip+)" lisp) t)
               (and (search "(the (unsigned-byte 32) +legs+)" lisp) t)
               (and (search "(i64+ (the (signed-byte 64) *logged*) 1)" lisp) t)
               (and (search "(setq *logged* " lisp) t)))
       '(t t t t))
(check "u64 arithmetic that is checked for overflow makes no bignums"
       (makes-little (scored 200000))
       '(18446744049414884320 :little))
(check "the types of numbers in local variables are declared, as a person would write them"
       (let ((lisp (with-output-to-string (out)
                     (rust:expand "fn paced(strokes: u32) -> f64 {
                                       let mut reach = 0.0;
                                       let glide = 1.5;
                                       let mut stroke = 0;
                                       while stroke < strokes { reach += glide; stroke += 1; }
                                       reach
                                   }"
                                  :stream out))))
         (list (and (search "(let* ((reach 0.0d0) (glide 1.5d0) (stroke 0))" lisp) t)
               (and (search "(declare (type double-float reach glide)" lisp) t)
               (and (search "(type (unsigned-byte 32) stroke))" lisp) t)))
       '(t t t))

(rust:rust "
fn fathomed(marks: &[u16]) -> u64 {
    let deep = |sounding: u32, under: f64| (sounding as f64) > under;
    let mut all: u64 = 0;
    for (at, mark) in marks.iter().enumerate() {
        if deep(*mark as u32, 2.5) {
            all += at as u64;
        }
    }
    all
}
")

(check "the numbers that a closure is given, and those that a pattern takes out, are declared too"
       (let ((lisp (with-output-to-string (out)
                     (rust:expand "fn fathomed(marks: &[u16]) -> u64 {
                                       let deep = |sounding: u32, under: f64| (sounding as f64) > under;
                                       let mut all: u64 = 0;
                                       for (at, mark) in marks.iter().enumerate() {
                                           if deep(*mark as u32, 2.5) { all += at as u64; }
                                       }
                                       all
                                   }"
                                  :stream out))))
         (list (fathomed (vector 9 1 2 3 0 65535))
               (and (search "(type (unsigned-byte 32) sounding)" lisp) t)
               (and (search "(type double-float under)" lisp) t)
               (and (search "(type (unsigned-byte 64) at)" lisp) t)
               ;; (a number that is only looked at, through a &, is the number)
               (and (search "(type (unsigned-byte 16) mark)" lisp) t)))
       '(8 t t t t))
(check "and so is the number that a loop is handed each time, by a Vec or by an iterator"
       (let ((lisp (with-output-to-string (out)
                     (rust:expand "fn hauled(nets: &Vec<f32>, lines: &[i16]) -> f32 {
                                       let mut catch = 0.0;
                                       for net in nets { catch += *net; }
                                       for line in lines.iter().rev() { catch -= *line as f32; }
                                       catch
                                   }"
                                  :stream out))))
         (list (and (search "(loop for net of-type single-float across nets" lisp) t)
               (and (search "(do-iter (line (iter-rev (vec-iter lines)) (signed-byte 16))" lisp) t)))
       '(t t))
(check "numbers of one type that a pattern takes out are declared together, as a person would write it"
       (let ((lisp (with-output-to-string (out)
                     (rust:expand "fn spread(tides: &[(u8, u8, f64)]) -> f64 {
                                       let (low, high, rise) = tides[0];
                                       (high - low) as f64 * rise
                                   }"
                                  :stream out))))
         (and (search "(declare (type (unsigned-byte 8) low high)" lisp)
              (search "(type double-float rise))" lisp)
              t)))
(check "a number is declared where it gets its name, when the pattern first takes it under another"
       ;; (`if let Some((name, ells)) = ells`: the place that is taken out of has
       ;; a name that the pattern gives to something else)
       (let ((lisp (with-output-to-string (out)
                     (rust:expand "struct Selvage { picks: u32 }
                                   impl Drop for Selvage { fn drop(&mut self) {} }
                                   fn cut(ells: Option<(Selvage, u16)>) -> u32 {
                                       if let Some((edge, ells)) = ells {
                                           edge.picks + ells as u32
                                       } else {
                                           0
                                       }
                                   }"
                                  :stream out))))
         (list (and (search "(let ((edge edge" lisp) t)
               (and (search "(declare (type (unsigned-byte 16) ells))" lisp) t)))
       '(t t))
(check "a loop's number that a closure in the loop takes is declared where the closure sees it"
       (let ((lisp (with-output-to-string (out)
                     (rust:expand "fn raised(sails: &Vec<f32>) -> f32 {
                                       let mut lift = 0.0;
                                       for sail in sails {
                                           let fill = |wind: f32| *sail * wind;
                                           lift += fill(0.5);
                                       }
                                       lift
                                   }"
                                  :stream out))))
         (and (search "(declare (type single-float sail))" lisp) t)))

;;; A `for` over the places of a row, `for x in row.iter_mut()`: what the body
;;; does through `x` is done to the item where it lies in the row, and no
;;; place is made for it. One is made where the body hands the place on.
(check "a loop over the places of a row goes through each where it lies, and makes no place"
       (let ((lisp (with-output-to-string (out)
                     (rust:expand "trait Rig { fn trim(&mut self, by: f32); }
                                   fn trimmed(rigs: &mut Vec<Box<dyn Rig>>, reefs: &mut [u8], knots: &mut [u16; 3]) {
                                       for rig in rigs.iter_mut() { rig.trim(0.5); }
                                       for reef in reefs.iter_mut() { *reef += 1; }
                                       for reef in reefs { if *reef > 4 { *reef = 0; } }
                                       for knot in knots { *knot *= 2; }
                                   }"
                                  :stream out))))
         (list (and (search "vec-iter-mut" lisp) t)
               (and (search "locative" lisp) t)
               (and (search "loc-value" lisp) t)
               (and (search "(rig.trim (aref " lisp) t)))
       '(nil nil nil t))
(check "a place that the body hands on is made, once in a turn, and what else the body does goes past it"
       (let ((lisp (with-output-to-string (out)
                     (rust:expand "fn eased(line: &mut u8) { *line -= 1; }
                                   fn slackened(sheets: &mut Vec<u8>) {
                                       for sheet in sheets.iter_mut() {
                                           *sheet += 3;
                                           eased(sheet);
                                       }
                                   }"
                                  :stream out))))
         (list (and (search "vec-iter-mut" lisp) t)
               (and (search "(sheet (locative (aref " lisp) t)
               (and (search "(eased sheet)" lisp) t)
               (and (search "loc-value sheet" lisp) t)))
       '(nil t t nil))
(check "a variable of the body's own that takes the loop's name is not the loop's"
       (progn
         (rust:rust "fn hauled_in(sheets: &mut Vec<u8>, spare: &mut u8) -> u8 {
                    for sheet in sheets.iter_mut() {
                        *sheet += 1;
                        let sheet = &mut *spare;
                        *sheet += 10;
                    }
                    *spare
                }")
         (let ((sheets (vector 1 2 3)) (spare 5))
           (list (hauled-in sheets (rust:locative spare)) sheets spare)))
       '(35 #(2 3 4) 35))

;;; Arithmetic on an integer that fills a machine word is done in the word:
;;; that it went over the edge is read off signs and carries, where a smaller
;;; integer is simply looked at afterwards. So every operation is tried at the
;;; edges of each type, and at the edges of the 32 and 62 bits that the short
;;; cuts turn on, against the same sum done with integers that have no edges.

(defparameter *machine-integers*
  '(("i8" 8 t) ("u8" 8 nil) ("i32" 32 t) ("u32" 32 nil)
    ("i64" 64 t) ("u64" 64 nil) ("isize" 64 t) ("usize" 64 nil)))

(defun sums-source (ending)
  "Rust functions that do one sum each, for every type of *MACHINE-INTEGERS*."
  (with-output-to-string (out)
    (loop for (type nil signed) in *machine-integers*
          do (loop for (name operator) in '(("add" "+") ("sub" "-") ("mul" "*") ("div" "/") ("rem" "%"))
                   do (format out "fn ~A_~A~A(a: ~A, b: ~A) -> ~A { a ~A b }~%"
                              name type ending type type type operator))
             (loop for (name operator) in '(("shl" "<<") ("shr" ">>"))
                   do (format out "fn ~A_~A~A(a: ~A, b: u32) -> ~A { a ~A b }~%"
                              name type ending type type operator))
             (when signed
               (format out "fn neg_~A~A(a: ~A, b: ~A) -> ~A { -a }~%" type ending type type type)))))

(rust:eval (sums-source "") :package :clrust-interop-test)
(let ((rust:*overflow-checks* nil))
  (rust:eval (sums-source "_released") :package :clrust-interop-test))

(defun edges (bits signed)
  "Integers of a type at and about where something changes."
  (let ((least (if signed (- (expt 2 (1- bits))) 0))
        (most (1- (expt 2 (if signed (1- bits) bits)))))
    (sort (remove-duplicates
           (remove-if-not (lambda (n) (<= least n most))
                          (loop for mark in (list 0 1 100 (expt 2 7) (expt 2 8) (expt 2 31) (expt 2 32)
                                                  3037000500 (expt 2 61) (expt 2 62) (expt 2 63)
                                                  (expt 2 64) #x9E3779B97F4A7C15 #x2545F4914F6CDD1D)
                                append (loop for n in (list (- mark 1) mark (+ mark 1))
                                             append (list n (- n))))))
          #'<)))

(defun fitted (n bits signed)
  "N as an integer of BITS bits holds what is left of it."
  (if signed
      (- (mod (+ n (expt 2 (1- bits))) (expt 2 bits)) (expt 2 (1- bits)))
      (mod n (expt 2 bits))))

(defun summed (name a b bits signed checked)
  "What Rust makes of the sum NAME of A and B: an integer, or :PANIC."
  (let ((least (if signed (- (expt 2 (1- bits))) 0))
        (most (1- (expt 2 (if signed (1- bits) bits)))))
    (flet ((kept (n) (cond ((<= least n most) n) (checked :panic) (t (fitted n bits signed)))))
      (cond ((equal name "add") (kept (+ a b)))
            ((equal name "sub") (kept (- a b)))
            ((equal name "mul") (kept (* a b)))
            ((equal name "neg") (kept (- a)))
            ;; (dividing by nought, or the least integer by -1, is a panic however it was built)
            ((member name '("div" "rem") :test #'equal)
             (cond ((zerop b) :panic)
                   ((and signed (= a least) (= b -1)) :panic)
                   ((equal name "div") (values (truncate a b)))
                   (t (rem a b))))
            ;; (a shift by the whole width or more panics, or without checks goes round)
            ((and checked (>= b bits)) :panic)
            ((equal name "shl") (fitted (ash a (mod b bits)) bits signed))
            ((equal name "shr") (ash a (- (mod b bits))))))))

(defun sums-astray (ending checked)
  "The sums that the Rust functions named with ENDING get wrong: the first few of them."
  (let ((astray '()) (tried 0))
    (loop for (type bits signed) in *machine-integers*
          do (dolist (name '("add" "sub" "mul" "div" "rem" "shl" "shr" "neg"))
               (let ((function (find-symbol (string-upcase (format nil "~A-~A~A" name type ending))
                                            :clrust-interop-test)))
                 (when function
                   (dolist (a (edges bits signed))
                     (dolist (b (if (member name '("shl" "shr") :test #'equal)
                                    '(0 1 7 8 31 32 33 62 63 64 65 200)
                                    (edges bits signed)))
                       (let ((got (handler-case (funcall function a b)
                                    (rust:rust-panic () :panic)))
                             (wanted (summed name a b bits signed checked)))
                         (incf tried)
                         (unless (eql got wanted)
                           (push (list name type a b :got got :wanted wanted) astray)))))))))
    (list (and (> tried 20000) :tried-enough) (last astray 4))))

(check "integers of every width add, subtract, multiply, divide, negate and shift as Rust's do, and panic where Rust's do"
       (sums-astray "" t)
       '(:tried-enough nil))
(check "and in a release build they wrap where Rust's do"
       (sums-astray "-RELEASED" nil)
       '(:tried-enough nil))
(check "each panic of a 64-bit sum says what Rust's says"
       (list (panic-message (add-u64 18446744073709551615 1))
             (panic-message (sub-u64 0 1))
             (panic-message (mul-i64 4611686018427387904 2))
             (panic-message (neg-i64 -9223372036854775808 0))
             (panic-message (shl-u64 1 64))
             (panic-message (shr-i64 -1 64))
             (panic-message (div-i64 -9223372036854775808 -1))
             (panic-message (rem-i64 -9223372036854775808 -1)))
       '("attempt to add with overflow"
         "attempt to subtract with overflow"
         "attempt to multiply with overflow"
         "attempt to negate with overflow"
         "attempt to shift left with overflow"
         "attempt to shift right with overflow"
         "attempt to divide with overflow"
         "attempt to calculate the remainder with overflow"))

;;; The methods that can overflow do as the operators do. `pow`, `abs`, `sum`
;;; and `product` panic where overflow is looked for, each time that a step of
;;; them overflows; in a release build they give what is left, which is what
;;; rustc's give. What Rust never works out is a panic in either build.

(defun overflowing-source (ending)
  "Rust functions that call one method each, named with ENDING."
  (with-output-to-string (out)
    (loop for (name signature body)
            in '(("power_i32" "(a: i32, n: u32) -> i32" "a.pow(n)")
                 ("power_u64" "(a: u64, n: u32) -> u64" "a.pow(n)")
                 ("power_i128" "(a: i128, n: u32) -> i128" "a.pow(n)")
                 ("size_i8" "(a: i8) -> i8" "a.abs()")
                 ("size_i64" "(a: i64) -> i64" "a.abs()")
                 ("total_i32" "(of: &[i32]) -> i32" "of.iter().sum()")
                 ("total_u8" "(of: &[u8]) -> u8" "of.iter().sum()")
                 ("total_i64" "(of: &[i64]) -> i64" "of.iter().sum()")
                 ("total_u64" "(of: &[u64]) -> u64" "of.iter().sum()")
                 ("times_i32" "(of: &[i32]) -> i32" "of.iter().product()")
                 ("times_u64" "(of: &[u64]) -> u64" "of.iter().product()")
                 ("times_i128" "(of: &[i128]) -> i128" "of.iter().product()")
                 ("left_over" "(a: i32, b: i32) -> i32" "a.rem_euclid(b)")
                 ("shared_out" "(a: i64, b: i64) -> i64" "a.div_euclid(b)")
                 ("digits_of" "(a: u32) -> u32" "a.ilog10()")
                 ("bits_of" "(a: i32) -> u32" "a.ilog2()")
                 ("root_of" "(a: i32) -> i32" "a.isqrt()")
                 ("kept_within" "(a: i32, low: i32, high: i32) -> i32" "a.clamp(low, high)"))
          do (format out "fn ~A~A~A { ~A }~%" name ending signature body))))

(rust:eval (overflowing-source "") :package :clrust-interop-test)
(let ((rust:*overflow-checks* nil))
  (rust:eval (overflowing-source "_released") :package :clrust-interop-test))

(check "pow, abs, sum and product panic where overflow is looked for, at the step that overflows"
       (list (panic-message (power-i32 2 31))
             (panic-message (power-u64 3 4000000001))
             (panic-message (size-i64 (- (expt 2 63))))
             (panic-message (total-i32 (vector 2147483647 1 -1)))
             (panic-message (total-u64 (vector (expt 2 63) (expt 2 63) 7)))
             (panic-message (times-i32 (vector 2147483647 2 0)))
             (panic-message (times-i128 (vector (1- (expt 2 127)) 3)))
             (total-i32 (vector -1 2147483647 1))
             (times-i32 (vector 0 2147483647 2)))
       '("attempt to exponentiate with overflow"
         "attempt to exponentiate with overflow"
         "attempt to negate with overflow"
         "attempt to add with overflow"
         "attempt to add with overflow"
         "attempt to multiply with overflow"
         "attempt to multiply with overflow"
         2147483647
         0))
(check "and each of those panics offers to go on with what a release build gives"
       (handler-bind ((rust:rust-panic (lambda (c) (declare (ignore c)) (invoke-restart 'rust:wrap))))
         (list (power-i32 3 40) (total-i32 (vector 2147483647 1 -1)) (times-u64 (vector (expt 2 63) 2 3))))
       '(689956897 2147483647 0))
(check "in a release build pow, abs, sum and product give what is left, as rustc's do"
       (list (list (power-i32-released 2 31) (power-i32-released 3 40) (power-i32-released -3 41)
                   (power-i32-released 46341 2))
             (list (power-u64-released 10 20) (power-u64-released 2 64) (power-u64-released 3 4000000001))
             (list (power-i128-released 10 39) (power-i128-released -7 77))
             (list (size-i8-released -128) (size-i8-released -127) (size-i64-released (- (expt 2 63))))
             (list (total-i32-released (vector 2147483647 1 -1)) (total-i32-released (vector 2147483647 1))
                   (total-i32-released (vector -2147483648 -1 -2147483648)))
             (list (total-u8-released (vector 200 100)) (total-u8-released (vector 255 255 255)))
             (list (total-i64-released (vector 9223372036854775807 9223372036854775807 5))
                   (total-i64-released (vector -9223372036854775808 -1)))
             (list (total-u64-released (vector 18446744073709551615 2))
                   (total-u64-released (vector (expt 2 63) (expt 2 63) 7)))
             (list (times-i32-released (vector 2147483647 2 0)) (times-i32-released (vector 65536 65536 3))
                   (times-i32-released (vector 2147483647 3)))
             (list (times-u64-released (vector (expt 2 63) 2 3))
                   (times-u64-released (vector 18446744073709551615 18446744073709551615)))
             (times-i128-released (vector (1- (expt 2 127)) 3)))
       '((-2147483648 689956897 -2069870691 -2147479015)
         (7766279631452241920 0 14057001685464014851)
         (-20847100762815390390123822295304634368 -32393025927814558723231432553894277863)
         (-128 127 -9223372036854775808)
         (2147483647 -2147483648 -1)
         (44 253)
         (3 9223372036854775807)
         (1 7)
         (0 0 2147483645)
         (0 1)
         170141183460469231731687303715884105725))
(check "what Rust never works out is a panic in a release build as well, in the same words"
       (list (panic-message (left-over-released 7 0))
             (panic-message (left-over-released -2147483648 -1))
             (panic-message (shared-out-released 7 0))
             (panic-message (shared-out-released -9223372036854775808 -1))
             (panic-message (digits-of-released 0))
             (panic-message (bits-of-released -4))
             (panic-message (root-of-released -4))
             (panic-message (kept-within-released 3 5 1))
             (list (left-over-released -7 2) (shared-out-released -7 2) (digits-of-released 1000)
                   (bits-of-released 8) (root-of-released 99) (kept-within-released 3 4 5)))
       '("attempt to calculate the remainder with a divisor of zero"
         "attempt to calculate the remainder with overflow"
         "attempt to divide by zero"
         "attempt to divide with overflow"
         "argument of integer logarithm must be positive"
         "argument of integer logarithm must be positive"
         "argument of integer square root cannot be negative"
         "min > max. min = 5, max = 1"
         (1 -4 3 3 9 4)))

;;; Rust's floats never trap, and Lisp's do: a Rust function sees to that for
;;; as long as it runs, whoever called it, and leaves things as they were.

(declaim (notinline lisp-quotient))
(defun lisp-quotient (a b) (/ a b))

(defun lisp-traps ()
  "What dividing by nought does in Lisp just now."
  (handler-case (progn (lisp-quotient 1d0 0d0) :no-trap)
    (division-by-zero () :trapped)))

(rust:rust "
fn slack(depth: f64) -> f64 {
    depth / 0.0
}

fn ebbing(depth: f64) -> f64 {
    let first = slack(depth);
    (first - first) + slack(-depth) / 0.0
}

fn aground(depth: f64) -> f64 {
    if slack(depth) > 1.0 {
        panic!(\"aground at {}\", depth);
    }
    depth
}
")

(check "a Rust function called from Lisp divides by nought as Rust does, and Lisp then as Lisp does"
       (list (lisp-traps) (slack 2d0) (lisp-traps))
       (list :trapped sb-ext:double-float-positive-infinity :trapped))
(check "a Rust function that another has called leaves the floats as its caller wants them"
       (list (sb-ext:float-nan-p (ebbing 2d0)) (lisp-traps))
       '(t :trapped))
(check "a panic on the way out of a Rust function leaves Lisp's floats as they were"
       (list (panic-message (aground 3d0)) (lisp-traps))
       '("aground at 3" :trapped))

;;; ------------------------------------------------------------------
;;; A BTreeMap is a row kept in order, and a VecDeque is a vector

(rust:rust "
use std::cmp::Reverse;
use std::collections::{BTreeMap, BTreeSet, BinaryHeap, LinkedList, VecDeque};

fn soundings() -> BTreeMap<String, u32> {
    BTreeMap::from([(String::from(\"spit\"), 4), (String::from(\"bar\"), 2), (String::from(\"reach\"), 9)])
}

fn deepen(chart: &mut BTreeMap<String, u32>, place: &str, by: u32) -> u32 {
    let depth = chart.entry(place.to_string()).or_insert(0);
    *depth += by;
    *depth
}

fn charted(chart: &BTreeMap<String, u32>) -> Vec<String> { chart.keys().cloned().collect() }

fn fathoms() -> BTreeSet<u32> { [7, 3, 5].into_iter().collect() }

fn least(marks: &BTreeSet<u32>) -> Option<u32> { marks.first().copied() }

fn waiting() -> VecDeque<u32> { VecDeque::from([2, 3]) }

fn jump(line: &mut VecDeque<u32>, n: u32) -> usize { line.push_front(n); line.len() }

fn at_anchor() -> VecDeque<u32> {
    let mut line: VecDeque<u32> = lisp!(\"(list 4 5 6)\");
    line.push_front(3);
    line.push_back(7);
    line
}

fn links() -> LinkedList<char> {
    let mut chain: LinkedList<char> = lisp!(\"(vector #\\\\b #\\\\c)\");
    chain.push_front('a');
    chain
}

fn stacked() -> BinaryHeap<u32> { BinaryHeap::from(vec![3, 9, 4]) }

fn heaviest(stack: &mut BinaryHeap<u32>) -> Option<u32> { stack.pop() }

fn heaped() -> BinaryHeap<u32> {
    let mut stack: BinaryHeap<u32> = lisp!(\"(list 2 7 5 9)\");
    stack.push(8);
    stack
}

fn turned(n: u32) -> Reverse<u32> { Reverse(n) }

fn inside(turned: Reverse<u32>) -> u32 { turned.0 }

fn before(a: &Reverse<u32>, b: &Reverse<u32>) -> bool { a < b }
")

(check "a BTreeMap comes back as a row in order, which SORTED-GET reads with a Lisp string"
       (let ((chart (soundings)))
         (list (rust:sorted-map-p chart) (rust:sorted-count chart)
               (rust:sorted-get "bar" chart) (rust:sorted-get "reach" chart)
               (multiple-value-list (rust:sorted-get "spit" chart))
               (multiple-value-list (rust:sorted-get "shoal" chart))))
       '(t 3 2 9 (4 t) (nil nil)))
(check "DO-SORTED walks one, in the order of its keys"
       (let ((seen '()))
         (rust:do-sorted (place depth (soundings)) (push (cons place depth) seen))
         (nreverse seen))
       '(("bar" . 2) ("reach" . 9) ("spit" . 4)))
(check "Lisp makes one for Rust to change"
       (let ((chart (rust:make-btree-map)))
         (setf (rust:sorted-get "spit" chart) 5
               (rust:sorted-get "bar" chart) 1)
         (list (deepen chart "spit" 2) (deepen chart "narrows" 30)
               (rust:sorted-get "spit" chart) (charted chart)))
       '(7 30 7 #("bar" "narrows" "spit")))
(check "and gives a key a new value, or takes it out"
       (let ((chart (soundings)))
         (setf (rust:sorted-get "bar" chart) 12)
         (list (rust:sorted-remove "reach" chart) (rust:sorted-remove "reach" chart)
               (rust:sorted-get "bar" chart) (charted chart)))
       '(t nil 12 #("bar" "spit")))
(check "a BTreeSet is one with no values: what it has under an element is the element"
       (let ((marks (fathoms)) (seen '()))
         (rust:do-sorted (mark same marks) (push (list mark same) seen))
         (list (nreverse seen) (least marks) (rust:sorted-get 5 marks)))
       (list '((3 3) (5 5) (7 7)) (rust:some 3) 5))
(check "Lisp makes a set, and Rust finds the least in it"
       (let ((marks (rust:make-btree-set)))
         (dolist (n '(9 2 6 2)) (setf (rust:sorted-get n marks) t))
         (list (rust:sorted-count marks) (least marks)))
       (list 3 (rust:some 2)))
(check "a VecDeque comes back as a vector" (waiting) #(2 3))
(check "which Rust can put something at the front of"
       (let ((line (waiting))) (list (jump line 1) line))
       '(3 #(1 2 3)))
(check "what Lisp hands back for a VecDeque is made into one that can grow" (at-anchor) #(3 4 5 6 7))
(check "and what it hands back for a LinkedList" (links) #(#\a #\b #\c))
(check "a BinaryHeap comes back as a vector, the greatest first" (stacked) #(9 3 4))
(check "which Rust takes the greatest from, time after time"
       (let ((stack (stacked))) (list (heaviest stack) (heaviest stack) stack))
       (list (rust:some 9) (rust:some 4) #(3)))
(check "what Lisp hands back for a BinaryHeap is made a heap of, whatever order it was in"
       (heaped)
       #(9 8 5 2 7))
(check "a Reverse is a struct with one thing in it, and the lesser of two is the one with more"
       (list (inside (turned 5)) (before (turned 5) (turned 7)) (before (turned 7) (turned 5))
             (princ-to-string (turned 5)))
       '(5 nil t "#<Reverse(5)>"))

;;; ------------------------------------------------------------------
;;; The collections: what each is not, said in this compiler's own words
;;; (rustc refuses every one of these programs too)

(defun in-main (&rest lines)
  "A program whose `main` is LINES, with the collections brought in."
  (format nil "use std::collections::*;~%fn main() {~%~{    ~A~%~}}~%" lines))

(check "a VecDeque is not a Vec: it has no `push`"
       (compile-error (in-main "let mut line: VecDeque<u8> = VecDeque::new();" "line.push(1);"))
       "error: no method named `push` found for type `VecDeque<u8>`")
(check "nor can it be sorted where it stands"
       (compile-error (in-main "let mut line: VecDeque<u8> = VecDeque::new();" "line.sort();"))
       "error: no method named `sort` found for type `VecDeque<u8>`")
(check "nor does it stand where a Vec is wanted"
       (compile-error (in-main "let line: VecDeque<u8> = VecDeque::new();" "let row: Vec<u8> = line;"))
       "error: mismatched types: expected `Vec<u8>`, found `VecDeque<u8>`")
(check "nor is a reference to it a slice"
       (compile-error (in-main "let line: VecDeque<u8> = VecDeque::new();" "let part: &[u8] = &line;"))
       "error: mismatched types: expected `&[u8]`, found `&VecDeque<u8>`")
(check "nor is a range of it one"
       (compile-error (in-main "let line: VecDeque<u8> = VecDeque::new();" "let part = &line[0..1];"))
       "error[E0308]: mismatched types")
(check "a VecDeque of one thing is not a VecDeque of another"
       (compile-error (in-main "let line: VecDeque<u8> = VecDeque::new();" "let wide: VecDeque<u16> = line;"))
       "error: mismatched types: expected `VecDeque<u16>`, found `VecDeque<u8>`")
(check "what is put in one is of its element type"
       (compile-error (in-main "let mut line: VecDeque<u8> = VecDeque::new();" "line.push_back(\"one\");"))
       "error: mismatched types: expected `u8`, found `&str`")
(check "a Vec is compared with a VecDeque only from the VecDeque's side"
       (compile-error (in-main "let line: VecDeque<u8> = VecDeque::new();" "let row = vec![1u8];"
                               "println!(\"{}\", row == line);"))
       "error[E0277]: can't compare `Vec<u8>` with `VecDeque<u8>`")
(check "and only for being equal"
       (compile-error (in-main "let line: VecDeque<u8> = VecDeque::new();" "let row = vec![1u8];"
                               "println!(\"{}\", line < row);"))
       "error[E0308]: mismatched types")
(check "a VecDeque is not compared with a LinkedList"
       (compile-error (in-main "let line: VecDeque<u8> = VecDeque::new();"
                               "let chain: LinkedList<u8> = LinkedList::new();"
                               "println!(\"{}\", line == chain);"))
       "error[E0277]: can't compare `VecDeque<u8>` with `LinkedList<u8>`")
(check "a LinkedList has no places to index"
       (compile-error (in-main "let chain: LinkedList<u8> = LinkedList::new();" "let first = chain[0];"))
       "error[E0608]: cannot index into a value of type `LinkedList<u8>`")
(check "nor to ask for"
       (compile-error (in-main "let chain: LinkedList<u8> = LinkedList::new();" "let second = chain.get(1);"))
       "error: no method named `get` found for type `LinkedList<u8>`")
(check "nor to put something in at"
       (compile-error (in-main "let mut chain: LinkedList<u8> = LinkedList::new();" "chain.insert(0, 4);"))
       "error: no method named `insert` found for type `LinkedList<u8>`")
(check "nor room to be made with"
       (compile-error (in-main "let chain: LinkedList<u8> = LinkedList::with_capacity(3);"))
       "error: cannot find function `LinkedList::with_capacity` in this scope")
(check "a queue that was not declared `mut` is not added to"
       (compile-error (in-main "let fixed: VecDeque<u8> = VecDeque::new();" "fixed.push_back(1);"))
       "error: cannot call `.push_back()`, which needs `&mut self`: `fixed` is not declared as mutable (write `let mut fixed`)")
(check "a BTreeMap is not a HashMap: it is not made with room"
       (compile-error (in-main "let chart: BTreeMap<u8, u8> = BTreeMap::with_capacity(4);"))
       "error: cannot find function `BTreeMap::with_capacity` in this scope")
(check "nor asked to make room"
       (compile-error (in-main "let mut chart: BTreeMap<u8, u8> = BTreeMap::new();" "chart.reserve(3);"))
       "error: no method named `reserve` found for type `BTreeMap<u8, u8>`")
(check "nor drained"
       (compile-error (in-main "let mut chart: BTreeMap<u8, u8> = BTreeMap::new();" "let all = chart.drain();"))
       "error: no method named `drain` found for type `BTreeMap<u8, u8>`")
(check "nor does it stand where a HashMap is wanted"
       (compile-error (in-main "let chart: BTreeMap<u8, u8> = BTreeMap::new();" "let table: HashMap<u8, u8> = chart;"))
       "error: mismatched types: expected `HashMap<u8, u8>`, found `BTreeMap<u8, u8>`")
(check "nor is it compared with one"
       (compile-error (in-main "let chart: BTreeMap<u8, u8> = BTreeMap::new();"
                               "let table: HashMap<u8, u8> = HashMap::new();"
                               "println!(\"{}\", chart == table);"))
       "error[E0308]: mismatched types")
(check "a HashMap has no first key"
       (compile-error (in-main "let mut table: HashMap<u8, u8> = HashMap::new();" "let low = table.pop_first();"))
       "error: no method named `pop_first` found for type `HashMap<u8, u8>`")
(check "nor an order, to be less than another by"
       (compile-error (in-main "let table: HashMap<u8, u8> = HashMap::new();"
                               "let other: HashMap<u8, u8> = HashMap::new();"
                               "println!(\"{}\", table < other);"))
       "error[E0369]: binary operation `<` cannot be applied to type `HashMap<u8, u8>`")
(check "the first of a BTreeMap is asked for as a key and its value"
       (compile-error (in-main "let chart: BTreeMap<u8, u8> = BTreeMap::new();" "let low = chart.first();"))
       "error: no method named `first` found for type `BTreeMap<u8, u8>`")
(check "and of a BTreeSet, as itself"
       (compile-error (in-main "let marks: BTreeSet<u8> = BTreeSet::new();" "let low = marks.first_key_value();"))
       "error: no method named `first_key_value` found for type `BTreeSet<u8>`")
(check "a range of a BTreeMap is a range of its keys"
       (compile-error (in-main "let chart: BTreeMap<char, u8> = BTreeMap::new();" "let some = chart.range(1..3);"))
       "error: mismatched types: expected `char`, found `{integer}`")
(check "a BTreeSet has no places to index"
       (compile-error (in-main "let marks: BTreeSet<u8> = BTreeSet::new();" "let low = marks[0];"))
       "error[E0608]: cannot index into a value of type `BTreeSet<u8>`")
(check "nor an end to push onto"
       (compile-error (in-main "let mut marks: BTreeSet<u8> = BTreeSet::new();" "marks.push(3);"))
       "error: no method named `push` found for type `BTreeSet<u8>`")
(check "a BTreeSet of one thing is not compared with a BTreeSet of another"
       (compile-error (in-main "let marks: BTreeSet<u8> = BTreeSet::new();" "let wide: BTreeSet<u16> = BTreeSet::new();"
                               "println!(\"{}\", marks == wide);"))
       "error[E0308]: mismatched types")
(check "two maps are not joined as two sets are"
       (compile-error (in-main "let chart: BTreeMap<u8, u8> = BTreeMap::new();" "let other: BTreeMap<u8, u8> = BTreeMap::new();"
                               "let both = &chart | &other;"))
       "error[E0369]: no implementation for `&BTreeMap<u8, u8> | &BTreeMap<u8, u8>`")
(check "nor a set of one kind with a set of the other"
       (compile-error (in-main "let marks: BTreeSet<u8> = BTreeSet::new();" "let seen: HashSet<u8> = HashSet::new();"
                               "let both = &seen | &marks;"))
       "error[E0308]: mismatched types")
(check "a map that was not declared `mut` is not added to"
       (compile-error (in-main "let chart = BTreeMap::new();" "chart.insert(1, 2);"))
       "error: cannot call `.insert()`, which needs `&mut self`: `chart` is not declared as mutable (write `let mut chart`)")
(check "a BinaryHeap is not equal to another: it has no `==`"
       (compile-error (in-main "let stack: BinaryHeap<u8> = BinaryHeap::new();" "let other = stack.clone();"
                               "println!(\"{}\", stack == other);"))
       "error[E0369]: binary operation `==` cannot be applied to type `BinaryHeap<u8>`")
(check "nor less than another"
       (compile-error (in-main "let stack: BinaryHeap<u8> = BinaryHeap::new();" "let other = stack.clone();"
                               "println!(\"{}\", stack < other);"))
       "error[E0369]: binary operation `<` cannot be applied to type `BinaryHeap<u8>`")
(check "it has no places to index"
       (compile-error (in-main "let stack: BinaryHeap<u8> = BinaryHeap::from([1]);" "let top = stack[0];"))
       "error[E0608]: cannot index into a value of type `BinaryHeap<u8>`")
(check "nor a first: the greatest is asked for with `peek`"
       (compile-error (in-main "let stack: BinaryHeap<u8> = BinaryHeap::from([1]);" "let top = stack.first();"))
       "error: no method named `first` found for type `BinaryHeap<u8>`")
(check "it is not sorted where it stands"
       (compile-error (in-main "let mut stack: BinaryHeap<u8> = BinaryHeap::from([1]);" "stack.sort();"))
       "error: no method named `sort` found for type `BinaryHeap<u8>`")
(check "nor asked whether it has something"
       (compile-error (in-main "let stack: BinaryHeap<u8> = BinaryHeap::from([1]);" "let has = stack.contains(&1);"))
       "error: no method named `contains` found for type `BinaryHeap<u8>`")
(check "what is in it is not changed where it lies"
       (compile-error (in-main "let mut stack: BinaryHeap<u8> = BinaryHeap::from([1]);"
                               "for n in stack.iter_mut() { *n += 1; }"))
       "error: no method named `iter_mut` found for type `BinaryHeap<u8>`")
(check "nor by looping over a `&mut` to it"
       (compile-error (in-main "let mut stack: BinaryHeap<u8> = BinaryHeap::from([1]);"
                               "for n in &mut stack { *n += 1; }"))
       "error[E0277]: `&mut BinaryHeap<u8>` is not an iterator")
(check "a BinaryHeap does not stand where a Vec is wanted"
       (compile-error (in-main "let stack: BinaryHeap<u8> = BinaryHeap::from([1]);" "let row: Vec<u8> = stack;"))
       "error: mismatched types: expected `Vec<u8>`, found `BinaryHeap<u8>`")
(check "what is pushed onto one is of its element type"
       (compile-error (in-main "let mut stack: BinaryHeap<u8> = BinaryHeap::new();" "stack.push(\"one\");"))
       "error: mismatched types: expected `u8`, found `&str`")
(check "a Reverse is not what is in it"
       (compile-error (in-main "let turned = std::cmp::Reverse(4u8);" "let n: u8 = turned;"))
       "error: mismatched types: expected `u8`, found `Reverse<u8>`")
(check "nor compared with it"
       (compile-error (in-main "println!(\"{}\", std::cmp::Reverse(1) < 2);"))
       "error[E0308]: mismatched types")
(check "and holds one thing"
       (compile-error (in-main "let turned = std::cmp::Reverse(1, 2);"))
       "error: struct `Reverse` takes 1 argument but 2 were supplied")

;;; ------------------------------------------------------------------
;;; What rustc refuses of impls for references, of defaults, of what is
;;; collected and compared, and of the clock: refused here too

(defun with-grid (&rest lines)
  "A program with a Grid that can be added to another by value, a trait that
is implemented for a reference to one, and a `main` that is LINES."
  (format nil "use std::ops::{Add, AddAssign, Neg};
#[derive(Debug, Clone)] struct Grid { cells: Vec<i32> }
impl Add for Grid { type Output = Grid; fn add(mut self, o: Grid) -> Grid { self.cells.extend(o.cells); self } }
impl Neg for Grid { type Output = Grid; fn neg(self) -> Grid { self } }
impl AddAssign for Grid { fn add_assign(&mut self, o: Grid) { self.cells.extend(o.cells); } }
trait Tally { fn tally(self) -> i32; }
impl Tally for &Grid { fn tally(self) -> i32 { self.cells.len() as i32 } }
trait Loud { fn loud(&self) -> String; }
impl Loud for &str { fn loud(&self) -> String { self.to_uppercase() } }
fn total<T: Tally>(of: T) -> i32 { of.tally() }
fn grid() -> Grid { Grid { cells: vec![1] } }
fn main() {~%~{    ~A~%~}}~%" lines))

(check "`Grid + Grid` is not `&Grid + &Grid`"
       (compile-error (with-grid "let (a, b) = (grid(), grid());" "let c = &a + &b;"))
       "error[E0369]: cannot add `&Grid` to `&Grid`")
(check "nor `-Grid` what `-&Grid` is"
       (compile-error (with-grid "let a = grid();" "let c = -&a;"))
       "error[E0600]: cannot apply unary operator `-` to type `&Grid`")
(check "nor `Grid += Grid` what `Grid += &Grid` is"
       (compile-error (with-grid "let (mut a, b) = (grid(), grid());" "a += &b;"))
       "error[E0308]: mismatched types")
(check "a trait that a reference implements is not one that the value does"
       (compile-error (with-grid "let a = grid();" "println!(\"{}\", total(a));"))
       "error[E0277]: the trait bound `Grid: Tally` is not satisfied")
(check "a method of the impl for `&str` that takes `&self` is not a String's"
       (compile-error (with-grid "let s = String::from(\"x\");" "println!(\"{}\", s.loud());"))
       "error: no method named `loud` found for type `String`")
(check "no trait of the library's that is no operator's is implemented for a reference here"
       (compile-error (with-grid "impl std::fmt::Display for &Grid { fn fmt(&self, _: &mut std::fmt::Formatter) -> std::fmt::Result { Ok(()) } }"))
       "error: implementing `Display` for `&Grid` is not supported")
(defun with-rack (&rest lines)
  "A program with a Rack that is shifted to the left by a `usize`, by value
and no other way, and a `main` that is LINES."
  (format nil "use std::ops::Shl;
#[derive(Debug, Clone)] struct Rack { pegs: Vec<u8> }
impl Shl<usize> for Rack { type Output = Rack; fn shl(self, by: usize) -> Rack { Rack { pegs: self.pegs[by..].to_vec() } } }
fn main() {
    let rack = Rack { pegs: vec![1, 2, 3] };~%~{    ~A~%~}}~%" lines))

(check "a shift is of what its impl is for, by what the impl names, and the way it goes"
       (list (compile-error (with-rack "println!(\"{:?}\", &rack << 1);"))
             (compile-error (with-rack "println!(\"{:?}\", rack << \"two\");"))
             (compile-error (with-rack "println!(\"{:?}\", rack << 1u8);"))
             (compile-error (with-rack "println!(\"{:?}\", rack >> 1);"))
             (compile-error (with-rack "let mut r = rack;" "r <<= 1;"))
             (compile-error (with-rack "let n: u32 = 1 << rack;"))
             (compile-error (with-rack "println!(\"{:?}\", 1.5 << 2);")))
       '("error[E0369]: no implementation for `&Rack << {integer}`"
         "error[E0308]: mismatched types"
         "error[E0308]: mismatched types"
         "error[E0369]: no implementation for `Rack >> {integer}`"
         "error[E0368]: binary assignment operation `<<=` cannot be applied to type `Rack`"
         "error[E0277]: no implementation for `u32 << Rack`"
         "error[E0369]: no implementation for `{float} << {integer}`"))
(check "and what is shifted by value is moved"
       (compile-error (with-rack "let moved = rack << 1;" "println!(\"{:?} {:?}\", moved, rack);"))
       "error[E0382]: borrow of moved value: `rack`")
(check "what a trait asks of its implementors, a String does not have"
       (compile-error "use std::ops::Add;
trait Element: Add<Output = Self> + Copy {}
impl Element for String {}
fn main() { }")
       "error[E0277]: cannot add `String` to `String`")
(check "nor is every number made from every other"
       (compile-error "trait Element: From<u8> {}
impl Element for i8 {}
fn main() { }")
       "error[E0277]: the trait bound `i8: From<u8>` is not satisfied")
(check "an impl's own `T` is not the trait's: what it says of it is held to that"
       (compile-error "struct Stack<T> { items: Vec<T> }
impl<T> From<Vec<T>> for Stack<T> { fn from(items: Vec<Vec<T>>) -> Self { Stack { items: Vec::new() } } }
fn main() { }")
       "error: method `from` has an incompatible type for the trait")

(check "a SystemTime is not taken from another"
       (compile-error (in-main "use std::time::SystemTime;" "let d = SystemTime::now() - SystemTime::now();"))
       "error[E0308]: mismatched types")
(check "nor a number added to one"
       (compile-error (in-main "use std::time::UNIX_EPOCH;" "let t = UNIX_EPOCH + 5;"))
       "error[E0308]: mismatched types")
(check "nor is it an Instant"
       (compile-error (in-main "use std::time::{Instant, SystemTime};"
                               "let d = SystemTime::now().duration_since(Instant::now());"))
       "error: mismatched types: expected `SystemTime`, found `Instant`")
(check "and how long it is since another is a Result"
       (compile-error (in-main "use std::time::{Duration, UNIX_EPOCH};"
                               "let d: Duration = UNIX_EPOCH.duration_since(UNIX_EPOCH);"))
       "error: mismatched types: expected `Duration`, found `Result<Duration, SystemTimeError>`")
(check "`catch_unwind` calls a closure that takes nothing"
       (compile-error (in-main "let r = std::panic::catch_unwind(|x: i32| x);"))
       "error: mismatched types: expected `fn() -> _`, found `fn(i32) -> i32`")
(check "and its Err is what was panicked with, not a String"
       (compile-error (in-main "let r: Result<u8, String> = std::panic::catch_unwind(|| 1u8);"))
       "error: mismatched types: expected `Result<u8, String>`, found `Result<u8, Box<dyn Any>>`")

(check "`#[derive(Default)]` asks a default of every field"
       (compile-error "struct Lamp;
#[derive(Default)] struct Post { lamp: Lamp, n: u8 }
fn main() { let p = Post::default(); }")
       "error[E0277]: the trait bound `Lamp: Default` is not satisfied")
(check "an Rc has a default if what is in it has"
       (compile-error "struct Lamp;
fn main() { let a: std::rc::Rc<Lamp> = std::rc::Rc::default(); }")
       "error[E0277]: the trait bound `Lamp: Default` is not satisfied")
(check "and has to be an Rc of something"
       (compile-error (in-main "let a = std::rc::Rc::default();"))
       "error: type annotations needed for `Rc<_>`")
(check "a String is not collected from numbers"
       (compile-error (in-main "let s: String = (1..3).collect();"))
       "error[E0277]: a value of type `String` cannot be built from an iterator over elements of type `{integer}`")
(check "nor a Vec of Strings"
       (compile-error (in-main "let v: Vec<String> = vec![1, 2].into_iter().collect();"))
       "error[E0277]: a value of type `Vec<String>` cannot be built from an iterator over elements of type `{integer}`")
(check "nor a number from anything"
       (compile-error (in-main "let n: u8 = vec![1u8, 2].into_iter().collect();"))
       "error[E0277]: a value of type `u8` cannot be built from an iterator over elements of type `u8`")
(check "nor does `from_iter` make a Vec of other things than it is given"
       (compile-error (in-main "let v: Vec<u8> = Vec::from_iter(vec![\"a\"]);"))
       "error: mismatched types: expected `Vec<u8>`, found `Vec<&str>`")
(check "a Vec of Strings is compared with a Vec of `&str`, but not with a Vec of numbers"
       (compile-error (in-main "let v = vec![String::from(\"a\")];" "let w = vec![1];" "println!(\"{}\", v == w);"))
       "error[E0277]: can't compare `String` with `{integer}`")
(check "arrays of different lengths are not compared"
       (compile-error (in-main "let a = [1, 2, 3];" "let b = [1, 2];" "println!(\"{}\", a == b);"))
       "error[E0277]: can't compare `[{integer}; 3]` with `[{integer}; 2]`")
(check "an Option of a String is not compared with an Option of a `&str`"
       (compile-error (in-main "let o = Some(String::from(\"x\"));" "println!(\"{}\", o == Some(\"x\"));"))
       "error: mismatched types: expected `String`, found `&str`")
(check "a Vec is not made from a number"
       (compile-error (in-main "let v = Vec::from(5);"))
       "error[E0277]: the trait bound `Vec<_>: From<{integer}>` is not satisfied")
(check "a slice of what is not Copy is not repeated"
       (compile-error (in-main "let v = vec![String::from(\"a\")];" "let w = v.repeat(2);"))
       "error[E0277]: the trait bound `String: Copy` is not satisfied")

;;; ------------------------------------------------------------------
;;; A range that is kept is a value of its own: a struct of the library's,
;;; one for each type that its ends are of.

(check "a range that Rust gives to Lisp is a struct with its ends in it, and shows itself as Rust writes it"
       (progn
         (rust:eval "use std::ops::{Range, RangeInclusive};
                     fn beds() -> Range<usize> { 2..9 }
                     fn weeks() -> RangeInclusive<u8> { 1..=4 }
                     fn width(of: Range<usize>) -> usize { of.end - of.start }
                     fn first_of(rest: &mut Range<usize>) -> Option<usize> { rest.next() }
                     fn spent() -> RangeInclusive<u8> { let mut w = weeks(); w.find(|_| false); w }"
                    :package "RANGES")
         (flet ((there (name &rest arguments) (apply (find-symbol name "RANGES") arguments)))
           (let ((beds (there "BEDS")))
             (list (prin1-to-string beds)
                   (prin1-to-string (there "WEEKS"))
                   (prin1-to-string (there "SPENT"))
                   (string (type-of beds))
                   (rust.std.ops::range<usize>-start beds)
                   (there "WIDTH" beds)
                   ;; a `&mut Range` is the range itself
                   (there "FIRST-OF" beds)
                   (progn (setf (rust.std.ops::range<usize>-end beds) 12)
                          (prin1-to-string beds))
                   (there "WIDTH" (rust.std.ops::make-range<usize> :start 4 :end 10))
                   ;; `Range` is `pub` in `std::ops`, so the package of that
                   ;; module exports what was made of it: once it is made, a
                   ;; person writes RUST.STD.OPS:MAKE-RANGE<USIZE>
                   (mapcar (lambda (name) (nth-value 1 (find-symbol name "RUST.STD.OPS")))
                           '("MAKE-RANGE<USIZE>" "RANGE<USIZE>-START" "RANGE<USIZE>"
                             "%MAKE-RANGE<USIZE>"))))))
       (list "#<2..9>" "#<1..=4>" "#<4..=4 (exhausted)>" "RANGE<USIZE>" 2 7 (rust:some 2) "#<3..12>" 6
             '(:external :external :external :internal)))
(check "one that is written at the prompt is that value; one that is gone through there is an iterator"
       (list (prin1-to-string (rust:eval "let n = 5; 0..n"))
             (prin1-to-string (rust:eval "'a'..='e'"))
             (rust:eval "(0..5).rev().collect::<Vec<_>>()")
             (type-of (rust:eval "(0..5).rev()")))
       (list "#<0..5>" "#<'a'..='e'>" #(4 3 2 1 0) 'clrust::iter))
(check "what a RangeInclusive keeps to itself is not named"
       (list (compile-error (in-main "let weeks = 1..=4;" "println!(\"{}\", weeks.start);"))
             (compile-error (in-main "let weeks = std::ops::RangeInclusive { start: 1, end: 4, exhausted: false };")))
       '("error[E0616]: field `start` of struct `RangeInclusive` is private"
         "error[E0451]: field `start` of struct `RangeInclusive` is private"))
(check "a range of one kind is not taken for another"
       (list (compile-error (in-main "let beds: std::ops::Range<usize> = ..5;"))
             (compile-error (in-main "let beds: std::ops::Range<usize> = 0..=5;"))
             (compile-error (in-main "let beds: std::ops::RangeInclusive<usize> = 0..5;"))
             (compile-error (in-main "let beds = 0..3u8;" "let wider: std::ops::Range<u16> = beds;"))
             (compile-error (in-main "let n: i32 = 0..3;")))
       '("error: mismatched types: expected `Range<usize>`, found `RangeTo<{integer}>`"
         "error: mismatched types: expected `Range<usize>`, found `RangeInclusive<{integer}>`"
         "error: mismatched types: expected `RangeInclusive<usize>`, found `Range<{integer}>`"
         "error: mismatched types: expected `Range<u16>`, found `Range<u8>`"
         "error: mismatched types: expected `i32`, found `Range<{integer}>`"))
(check "a range is gone through by value: not behind a `&`, and not when it is of what cannot be counted"
       (list (compile-error (in-main "let beds = 0..5;" "for bed in &beds { println!(\"{bed}\"); }"))
             (compile-error (in-main "let span = 0.5..2.5;" "for x in span { println!(\"{x}\"); }"))
             (compile-error (in-main "let span = 0.5..2.5;" "let v: Vec<f64> = span.map(|x| x * 2.0).collect();")))
       '("error[E0277]: `&std::ops::Range<{integer}>` is not an iterator"
         "error[E0277]: `std::ops::Range<{float}>` is not an iterator"
         "error: no method named `map` found for type `Range<{float}>`"))
(check "nor is a range of floats that is said to be one"
       (list (compile-error (in-main "let span: std::ops::Range<f64> = 0.5..2.5;" "for x in span { println!(\"{x}\"); }"))
             (compile-error (in-main "let span: std::ops::Range<f64> = 0.5..2.5;" "let v: Vec<f64> = span.map(|x| x * 2.0).collect();")))
       '("error[E0277]: `std::ops::Range<f64>` is not an iterator"
         "error: no method named `map` found for type `Range<f64>`"))
(check "a search moves the range along: so it has to be `mut`, whichever search it is"
       (list (compile-error (in-main "let beds = 0..3;" "println!(\"{:?}\", beds.find(|n| *n > 1));"))
             (compile-error (in-main "let beds = 0..3;" "println!(\"{:?}\", beds.rfind(|n| *n > 1));"))
             (compile-error (in-main "let beds = 1..=3;" "println!(\"{}\", beds.any(|n| n > 1));")))
       '("error: cannot call `.find()`, which needs `&mut self`: `beds` is not declared as mutable (write `let mut beds`)"
         "error: cannot call `.rfind()`, which needs `&mut self`: `beds` is not declared as mutable (write `let mut beds`)"
         "error: cannot call `.any()`, which needs `&mut self`: `beds` is not declared as mutable (write `let mut beds`)"))
(check "a range that is gone through where it is written is no struct; one that is handed on is"
       (let ((rust:*crate-package* (find-package :clrust-interop-test)))
         (flet ((lisp-of (source)
                  (string-upcase (with-output-to-string (out) (rust:expand source :stream out)))))
           (list (search "RANGE<U32>" (lisp-of "fn doubled(n: u32) -> u32 { (0..n).map(|i| i * 2).sum() }"))
                 (search "RANGE<U32>" (lisp-of "fn longest(n: u32) -> Option<u32> { (1..=n).rev().find(|i| i % 7 == 0) }"))
                 (and (search "RANGE<U32>" (lisp-of "fn kept(n: u32) -> std::ops::Range<u32> { 0..n }")) t))))
       '(nil nil t))
(check "going through it uses it up, and changes it"
       (list (compile-error (in-main "let beds = 0..3;" "for bed in beds { print!(\"{bed}\"); }" "println!(\"{}\", beds.start);"))
             (compile-error (in-main "let beds = 0..3;" "let other = beds;" "println!(\"{:?} {:?}\", beds, other);"))
             (compile-error (in-main "let beds = 0..3;" "println!(\"{:?}\", beds.next());")))
       '("error[E0382]: borrow of moved value: `beds`"
         "error[E0382]: borrow of moved value: `beds`"
         "error: cannot call `.next()`, which needs `&mut self`: `beds` is not declared as mutable (write `let mut beds`)"))
(check "it is held to what its ends are lent"
       (compile-error (in-main "let mut low = 1;" "let span = &low..&9;" "low = 5;" "println!(\"{:?}\", span);"))
       "error[E0506]: cannot assign to `low` because it is borrowed")
(check "a range has no order, is not shown by `{}`, and is an index only of `usize`s"
       (list (compile-error (in-main "let a = 1..3;" "let b = 1..4;" "println!(\"{}\", a < b);"))
             (compile-error (in-main "let a = 1..3;" "println!(\"{}\", a);"))
             (compile-error (in-main "let a: std::ops::Range<i32> = 0..3;" "let v = vec![1, 2, 3, 4];" "println!(\"{:?}\", &v[a]);"))
             (compile-error (in-main "let a = 0..3;" "let b = 'a'..'c';" "println!(\"{}\", a == b);")))
       '("error[E0369]: binary operation `<` cannot be applied to type `std::ops::Range<{integer}>`"
         "error[E0277]: `std::ops::Range<{integer}>` doesn't implement `std::fmt::Display`"
         "error[E0277]: the type `[{integer}]` cannot be indexed by `std::ops::Range<i32>`"
         "error[E0308]: mismatched types"))
(check "`eq` asks a range that is an iterator as one: it takes it, and takes no `&` of another"
       (list (compile-error (in-main "let a = 0..4;" "let same = a.eq(0..4);" "println!(\"{} {}\", same, a.start);"))
             (compile-error (in-main "let a = 0..4;" "let b = 0..4;" "println!(\"{}\", a.eq(&b));")))
       '("error[E0382]: borrow of moved value: `a`"
         "error[E0277]: `&std::ops::Range<{integer}>` is not an iterator"))

(check "an array is mapped as it stands; a Vec and a slice are not"
       (list (rust:eval "[1, 2, 3].map(|n| n * 10)")
             (compile-error (in-main "let v = vec![1, 2];" "let w = v.map(|n| n + 1);"))
             (compile-error (in-main "let a = [1, 2];" "let s = &a[..];" "let w = s.map(|n| n + 1);")))
       '(#(10 20 30)
         "error: no method named `map` found for type `Vec<{integer}>`"
         "error: no method named `map` found for type `&[{integer}]`"))

;;; ------------------------------------------------------------------
;;; ------------------------------------------------------------------
;;; The clone of an iterator (CLONE-ITER, in rt-values.lisp). What a program
;;; sees of one is in tests/a_second_look.rs, where rustc says what is right.
;;; Here is what rustc knows nothing of: that an iterator and its clones stay
;;; each a queue of its own whatever is asked of them and in whatever order,
;;; and that what all of them have had is not kept.

(defun queues-agree (kind count steps how state)
  "Clone an iterator over COUNT items and its clones, and take from them, at
random for STEPS steps: each has to do what a list of its own would. KIND is
:BOTH-ENDS, :FRONT or :PEEKABLE; HOW is what CLONE-ITER is told of the items.
NIL if they agree, and otherwise what went wrong."
  (let* ((items (loop for k below count collect (if (eq how :share) k (format nil "item ~D" k))))
         (source (ecase kind
                   (:both-ends (let ((v (coerce items 'simple-vector)))
                                 (clrust::iter-map (clrust::range-iter 0 count) (lambda (k) (svref v k)))))
                   (:front (clrust::list-iter (copy-list items)))
                   (:peekable (clrust::iter-peekable (clrust::list-iter (copy-list items))))))
         (readers (list (cons source (copy-list items)))))
    (flet ((wrong (what got want)
             (unless (equal got want)
               (return-from queues-agree (list what got want kind count how)))))
      (dotimes (step steps)
        (let* ((reader (nth (random (length readers) state) readers))
               (it (car reader))
               (left (cdr reader)))
          (case (random 10 state)
            ((0 1) (when (clrust.runtime::iter-back it)
                     (wrong :back (funcall (clrust.runtime::iter-back it)) (if left (car (last left)) 'clrust.runtime::%done))
                     (setf (cdr reader) (butlast left))))
            (2 (when (clrust.runtime::iter-len it)
                 (wrong :len (funcall (clrust.runtime::iter-len it)) (length left))))
            ((3 4) (when (clrust.runtime::iter-peek it)
                     (wrong :peek (funcall (clrust.runtime::iter-peek it)) (if left (first left) 'clrust.runtime::%done))))
            ((5 6) (push (cons (clrust.runtime::clone-iter it how) (copy-list left)) readers))
            (t (wrong :next (funcall (clrust.runtime::iter-next it)) (if left (first left) 'clrust.runtime::%done))
               (setf (cdr reader) (rest left))))))
      (dolist (reader readers nil)
        (wrong :rest (coerce (clrust::iter-collect (car reader)) 'list) (cdr reader))))))

(check "an iterator and its clones are each a queue of their own, whatever is asked of them"
       (let ((state (sb-ext:seed-random-state 1805)))
         (block trials
           (dolist (kind '(:both-ends :front :peekable))
             (dolist (how '(:share t))
               (dotimes (trial 300)
                 (let ((wrong (queues-agree kind (random 9 state) (1+ (random 40 state)) how state)))
                   (when wrong (return-from trials wrong))))))))
       nil)

(check "the clone of an iterator is another iterator, and an item that they cannot share is cloned"
       (let* ((source (clrust::list-iter (list "fore" "aft")))
              (clone (clrust.runtime::clone-iter source t))
              (mine (funcall (clrust.runtime::iter-next source)))
              (theirs (funcall (clrust.runtime::iter-next clone))))
         (list (eq source clone) (string= mine theirs) (eq mine theirs)))
       '(nil t nil))

(check "what an iterator and its clone have both had is let go"
       (let* ((made '())
              (source (clrust.runtime::make-iter (lambda ()
                                           (let ((item (make-array 16)))
                                             (push (sb-ext:make-weak-pointer item) made)
                                             item))))
              (clone (clrust.runtime::clone-iter source :share)))
         (dotimes (step 400)
           (funcall (clrust.runtime::iter-next source))
           (funcall (clrust.runtime::iter-next clone)))
         (sb-ext:gc :full t)
         ;; (both are in use until here, and so is what they share)
         (funcall (clrust.runtime::iter-next source))
         (funcall (clrust.runtime::iter-next clone))
         (> (count nil made :key #'sb-ext:weak-pointer-value) 300))
       t)

;;; `{:?}` of an iterator. Every iterator is one type here, which does not say
;;; what made it: one that the argument makes from a collection or a string is
;;; printed as rustc prints it (tests/fmt_iterators.rs), and any other is
;;; refused, in this compiler's own words, where rustc would print it.

(defun says-p (words said)
  "Is SAID, which is what compiling something came to, an error with WORDS in it?"
  (and (stringp said) (search words said) t))

(check "an iterator that a variable holds is not printed by {:?}"
       (compile-error "fn snuffers_shown(snuffers: &[u8]) {
                           let held = snuffers.iter();
                           println!(\"{:?}\", held);
                       }")
       (concatenate 'string
                    "error: `{:?}` cannot print `impl Iterator<Item = &u8>` as rustc does: an iterator is "
                    "printed only where the argument is the call that makes it from a collection or a "
                    "string, as `v.iter()` and `map.keys()` are. Collect it first, as in "
                    "`.collect::<Vec<_>>()`, and print that"))
(check "nor is one that is made from another"
       (says-p "`{:?}` cannot print `impl Iterator<Item = (usize, &u8)>` as rustc does"
               (compile-error "fn snuffers_counted(snuffers: &[u8]) -> String {
                                   format!(\"{:?}\", snuffers.iter().enumerate())
                               }")))
(check "nor what holds one, whether its Debug is derived or the library's"
       (list (says-p "`{:?}` cannot print `Sconce` as rustc does"
                     (compile-error "#[derive(Debug)]
                                     struct Sconce<'a> { tapers: std::str::Chars<'a>, lit: bool }
                                     fn sconce_shown(sconce: &Sconce) { println!(\"{:?}\", sconce); }"))
             (says-p "`{:?}` cannot print `Option<impl Iterator<Item = char>>` as rustc does"
                     (compile-error "fn tapers_shown(tapers: &str) {
                                         println!(\"{:?}\", Some(tapers.chars()));
                                     }")))
       '(t t))
(check "nor by dbg!, which gives back what it printed"
       (compile-error "fn snuffers_left(snuffers: &[u8]) -> usize { dbg!(snuffers.iter()).count() }")
       (concatenate 'string
                    "error: `dbg!` cannot print `impl Iterator<Item = &u8>` as rustc does: an iterator "
                    "does not say here what made it, which rustc writes. Collect it first, as in "
                    "`.collect::<Vec<_>>()`, and print that"))
(check "nor where a generic function is given one to print"
       (says-p "`{:?}` cannot print `impl Iterator<Item = &u8>` as rustc does"
               (compile-error "fn taper_said<T: std::fmt::Debug>(taper: T) -> String {
                                   format!(\"{:?}\", taper)
                               }
                               fn tapers_said(tapers: &[u8]) -> String { taper_said(tapers.iter()) }")))
(check "what holds an iterator and has an `impl Debug` of its own is printed"
       (progn
         (rust:eval "use std::fmt;
                     struct Candelabrum<'a> { arms: std::slice::Iter<'a, u8> }
                     impl fmt::Debug for Candelabrum<'_> {
                         fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
                             write!(f, \"{} arms\", self.arms.len())
                         }
                     }
                     fn candelabrum_shown(arms: &[u8]) -> String {
                         format!(\"{:?} {:?}\", Candelabrum { arms: arms.iter() }, arms.iter())
                     }"
                    :package :clrust-interop-test)
         (funcall (find-symbol "CANDELABRUM-SHOWN" :clrust-interop-test) (vector 3 5)))
       "2 arms Iter([3, 5])")

;;; ------------------------------------------------------------------
;;; The checks of types and names

(defun functions-named (start package)
  "The names of the functions of PACKAGE that begin with START, in order."
  (let ((found '()))
    (do-symbols (sym package)
      (when (and (eq (symbol-package sym) (find-package package))
                 (fboundp sym)
                 (eql (mismatch start (symbol-name sym)) (cl:length start)))
        (pushnew (symbol-name sym) found :test #'string=)))
    (sort found #'string<)))

(defun call-in (package name)
  (funcall (find-symbol name package)))

(check "what is made for a type has the short name, where no other type would have it"
       (progn
         (rust:eval "
use std::rc::Rc;
mod kiln { #[derive(Debug)] pub struct Batch { pub cone: u8 } }
fn tag<T: std::fmt::Debug>(what: T) -> String { format!(\"<{:?}>\", what) }
fn fired() -> String { tag(Rc::new(kiln::Batch { cone: 6 })) }
fn lent() -> String { let mut count = 3; tag(&mut count) }" :package "TY-NAMES-ALONE")
         (cl:list (functions-named "TAG<" "TY-NAMES-ALONE")
                  (call-in "TY-NAMES-ALONE" "FIRED")
                  (call-in "TY-NAMES-ALONE" "LENT")))
       '(("TAG<&I32>" "TAG<RC<BATCH>>") "<Batch { cone: 6 }>" "<3>"))

(defparameter *two-of-each* "
use std::rc::Rc;
mod kiln { #[derive(Debug)] pub struct Batch { pub cone: u8 } }
mod loom { #[derive(Debug)] pub struct Batch { pub ends: u32 } }
#[derive(Debug)] struct Unit;
fn tag<T: std::fmt::Debug>(what: T) -> String { format!(\"<{:?}>\", what) }
fn fired() -> String { tag(Rc::new(kiln::Batch { cone: 6 })) }
fn woven() -> String { tag(Rc::new(loom::Batch { ends: 40 })) }
fn lent() -> String { let mut count = 3; let seen = tag(&count); seen + &tag(&mut count) }
fn units() -> String { tag(()) + &tag(Unit) }")

(defun two-of-each (package)
  (cl:list (functions-named "TAG<" package)
           (call-in package "FIRED") (call-in package "WOVEN")
           (call-in package "LENT") (call-in package "UNITS")))

(check "of two types that would have one name, the first has it and the other is written in full"
       (progn (rust:eval *two-of-each* :package "TY-NAMES-TWO")
              (two-of-each "TY-NAMES-TWO"))
       '(("TAG<&I32>" "TAG<&MUT.I32>" "TAG<CRATE.UNIT>" "TAG<RC<BATCH>>" "TAG<RC<LOOM.BATCH>>" "TAG<UNIT>")
         "<Batch { cone: 6 }>" "<Batch { ends: 40 }>" "<3><3>" "<()><Unit>"))

(check "and each keeps its name when they are compiled again, whichever comes first then"
       (progn (rust:eval "
fn woven() -> String { tag(Rc::new(loom::Batch { ends: 41 })) }
fn fired() -> String { tag(Rc::new(kiln::Batch { cone: 7 })) }
fn lent() -> String { let mut count = 4; let changed = tag(&mut count); changed + &tag(&count) }
fn units() -> String { tag(Unit) + &tag(()) }" :package "TY-NAMES-TWO")
              (two-of-each "TY-NAMES-TWO"))
       '(("TAG<&I32>" "TAG<&MUT.I32>" "TAG<CRATE.UNIT>" "TAG<RC<BATCH>>" "TAG<RC<LOOM.BATCH>>" "TAG<UNIT>")
         "<Batch { cone: 7 }>" "<Batch { ends: 41 }>" "<4><4>" "<Unit><()>"))

(check "a type of the library that comes second to its name is written with STD, or with a number"
       (progn
         (rust:eval "
#[derive(Debug)] struct Unit;
#[derive(Debug)] enum Option<T> { Stocked(T), SoldOut }
fn tag<T: std::fmt::Debug>(what: T) -> String { format!(\"<{:?}>\", what) }
fn units() -> String { tag(Unit) + &tag(()) }
fn stock() -> String { tag(Option::Stocked(2u8)) + &tag(Option::<u8>::SoldOut) + &tag(Some(2u8)) }
fn lent() -> String { let mut count = 3; let changed = tag(&mut count); changed + &tag(&count) }"
                    :package "TY-NAMES-LATE")
         (cl:list (functions-named "TAG<" "TY-NAMES-LATE")
                  (call-in "TY-NAMES-LATE" "UNITS") (call-in "TY-NAMES-LATE" "STOCK")
                  (call-in "TY-NAMES-LATE" "LENT")))
       '(("TAG<&I32>" "TAG<&I32~2>" "TAG<OPTION<U8>>" "TAG<STD.OPTION<U8>>" "TAG<STD.UNIT>" "TAG<UNIT>")
         "<Unit><()>" "<Stocked(2)><SoldOut><Some(2)>" "<3><3>"))

(defun first-error (source package)
  "The first line of the error that compiling SOURCE in PACKAGE gives, or :COMPILED."
  (handler-case (progn (rust:eval source :package package) :compiled)
    (rust:rust-compile-error (e)
      (let ((text (princ-to-string e)))
        (subseq text 0 (position #\Newline text))))))

(defun said-of (source package)
  "What compiling SOURCE in PACKAGE says besides what it defines: the first
line of each note and warning, in order."
  (let ((said (make-string-output-stream)))
    (let ((*error-output* said))
      (rust:eval source :package package))
    (let ((lines '()))
      (with-input-from-string (in (get-output-stream-string said))
        (loop for line = (read-line in nil)
              while line
              do (when (or (eql (search "note: " line) 0) (eql (search "warning: " line) 0))
                   (push line lines))))
      (nreverse lines))))

(defun call-of (package name &rest arguments)
  (apply (find-symbol name package) arguments))

;;; Two names of Rust that fold to one name of Lisp are two things still: the
;;; first has the name, the second has it with ~2 after it, and a note says so.
;;; See src/check/names.lisp.

(check "two constants of impls that would have one name are two constants: the second has ~2 after its name, and says so"
       (cl:list (said-of "
mod alarm { pub struct Mode; }
mod mode { pub trait Show { const KEY: u8; } }
trait Show { const KEY: u8; }
struct Alarm;
impl Show for alarm::Mode { const KEY: u8 = 1; }
impl mode::Show for Alarm { const KEY: u8 = 2; }
fn keys() -> (u8, u8) { (<alarm::Mode as Show>::KEY, <Alarm as mode::Show>::KEY) }" "TY-NAMES-CONSTS")
                (call-in "TY-NAMES-CONSTS" "KEYS")
                (symbol-value (find-symbol "+ALARM.MODE.SHOW.KEY+" "TY-NAMES-CONSTS"))
                (symbol-value (find-symbol "+ALARM.MODE.SHOW.KEY+~2" "TY-NAMES-CONSTS")))
       '(("note: `<Mode as Show>::KEY` and `<Alarm as Show>::KEY` would both be +ALARM.MODE.SHOW.KEY+ in Lisp; `<Mode as Show>::KEY` is, and `<Alarm as Show>::KEY` is +ALARM.MODE.SHOW.KEY+~2")
         #(1 2) 1 2))

(check "two variants of an enum that would be one keyword are two keywords, and two variants"
       (cl:list (said-of "
#[derive(Debug, Clone, Copy, PartialEq, PartialOrd)]
enum Size { Kb, KB, Mb }
fn bits(size: Size) -> u32 { match size { Size::Kb => 1_000, Size::KB => 8_000, Size::Mb => 1_000_000 } }
fn sizes() -> (Size, Size, Size) { (Size::Kb, Size::KB, Size::Mb) }
fn said() -> String {
    format!(\"{:?} {:?} {} {} {}\", Size::Kb, Size::KB, Size::Kb == Size::KB, Size::Kb < Size::KB, Size::KB as u8)
}" "TY-NAMES-VARIANTS")
                (call-in "TY-NAMES-VARIANTS" "SIZES")
                (mapcar (lambda (size) (call-of "TY-NAMES-VARIANTS" "BITS" size)) '(:kb :kb~2 :mb))
                (call-in "TY-NAMES-VARIANTS" "SAID"))
       '(("note: `Size::Kb` and `Size::KB` would both be :KB in Lisp; `Size::Kb` is, and `Size::KB` is :KB~2")
         #(:kb :kb~2 :mb) (1000 8000 1000000) "Kb KB false true 1"))

(check "however their names differ, wherever in the enum they are, and whatever it is an enum of"
       (cl:list (said-of "
#[derive(Debug, PartialEq)] enum Wire { Http2, Quic(u8), HTTP2 }
#[derive(Debug, PartialEq)] enum Stop { HalfStep, Whole, Half_Step }
mod rack { #[derive(Debug, PartialEq)] pub enum Slot<T> { Empty, Held(T), EMPTY } }
fn wires() -> (Wire, Wire, Wire) { (Wire::Http2, Wire::Quic(3), Wire::HTTP2) }
fn stops() -> (Stop, Stop, Stop) { (Stop::HalfStep, Stop::Whole, Stop::Half_Step) }
fn slots() -> (rack::Slot<u8>, rack::Slot<bool>, rack::Slot<u8>, rack::Slot<bool>) {
    (rack::Slot::Empty, rack::Slot::Empty, rack::Slot::EMPTY, rack::Slot::EMPTY)
}
fn said() -> String {
    format!(\"{:?} {:?} {:?} {:?} {:?} {}\", Wire::HTTP2, Stop::Half_Step, rack::Slot::<u8>::EMPTY,
            rack::Slot::Held(4u8), rack::Slot::<bool>::Empty, rack::Slot::<u8>::Empty == rack::Slot::EMPTY)
}" "TY-NAMES-FOLDED-VARIANTS")
                (let ((wires (call-in "TY-NAMES-FOLDED-VARIANTS" "WIRES")))
                  (cl:list (aref wires 0) (aref wires 2)))
                (call-in "TY-NAMES-FOLDED-VARIANTS" "STOPS")
                (call-in "TY-NAMES-FOLDED-VARIANTS" "SLOTS")
                (call-in "TY-NAMES-FOLDED-VARIANTS" "SAID"))
       '(("note: `Wire::Http2` and `Wire::HTTP2` would both be :HTTP2 in Lisp; `Wire::Http2` is, and `Wire::HTTP2` is :HTTP2~2"
          "note: `Stop::HalfStep` and `Stop::Half_Step` would both be :HALF-STEP in Lisp; `Stop::HalfStep` is, and `Stop::Half_Step` is :HALF-STEP~2"
          "note: `Slot::Empty` and `Slot::EMPTY` would both be :EMPTY in Lisp; `Slot::Empty` is, and `Slot::EMPTY` is :EMPTY~2")
         (:http2 :http2~2)
         #(:half-step :whole :half-step~2)
         #(:empty :empty :empty~2 :empty~2)
         "HTTP2 Half_Step EMPTY Held(4) Empty false"))

(check "an enum that is compiled again has the keywords that it had, and says again which is which"
       (cl:list (said-of "
#[derive(Debug, Clone, Copy, PartialEq, PartialOrd)]
enum Size { Kb, KB, Mb }
fn large() -> Size { Size::KB }" "TY-NAMES-VARIANTS")
                (call-in "TY-NAMES-VARIANTS" "LARGE")
                (call-of "TY-NAMES-VARIANTS" "BITS" :kb~2))
       '(("note: `Size::Kb` and `Size::KB` would both be :KB in Lisp; `Size::Kb` is, and `Size::KB` is :KB~2")
         :kb~2 8000))

(check "two enums may each have a variant by one name, and a variant with fields is no keyword"
       (progn
         (rust:eval "
#[derive(Debug, Clone, Copy, PartialEq)] enum Size { Mb, Gb }
#[derive(Debug, Clone, Copy, PartialEq)] enum Rate { Mb, MbPerSecond }
#[derive(Debug, Clone, Copy, PartialEq)] enum Packet { Ack, ACK(u8), Nak }
fn said() -> String {
    format!(\"{:?} {:?} {:?} {:?} {}\", Size::Mb, Rate::Mb, Packet::Ack, Packet::ACK(3), Packet::Ack == Packet::ACK(0))
}
fn sizes() -> (Size, Rate, Packet) { (Size::Mb, Rate::Mb, Packet::Ack) }" :package "TY-NAMES-ENUMS")
         (cl:list (call-in "TY-NAMES-ENUMS" "SAID") (call-in "TY-NAMES-ENUMS" "SIZES")))
       '("Mb Mb Ack ACK(3) false" #(:mb :mb :ack)))

(check "two constants that would be one Lisp variable are two variables"
       (cl:list (said-of "
struct Tank;  impl Tank { const Mb: u32 = 1 << 20; const MB: u32 = 1_000_000; }
const Kb: u32 = 1_024;  const KB: u32 = 1_000;
static HalfStep: u8 = 1;  static Half_Step: u8 = 2;
mod rack { pub const Slot: u8 = 5;  pub const SLOT: u8 = 6; }
fn all() -> (u32, u32, u32, u32, u8, u8, u8, u8) {
    (Tank::Mb, Tank::MB, Kb, KB, HalfStep, Half_Step, rack::Slot, rack::SLOT)
}" "TY-NAMES-FOLDED")
                (call-in "TY-NAMES-FOLDED" "ALL")
                (mapcar (lambda (name) (symbol-value (find-symbol name "TY-NAMES-FOLDED")))
                        '("+TANK.MB+" "+TANK.MB+~2" "+KB+" "+KB+~2" "*HALF-STEP*" "*HALF-STEP*~2"))
                (mapcar (lambda (name) (symbol-value (find-symbol name "TY-NAMES-FOLDED.RACK")))
                        '("+SLOT+" "+SLOT+~2")))
       '(("note: `Tank::Mb` and `Tank::MB` would both be +TANK.MB+ in Lisp; `Tank::Mb` is, and `Tank::MB` is +TANK.MB+~2"
          "note: `Kb` and `KB` would both be +KB+ in Lisp; `Kb` is, and `KB` is +KB+~2"
          "note: `HalfStep` and `Half_Step` would both be *HALF-STEP* in Lisp; `HalfStep` is, and `Half_Step` is *HALF-STEP*~2"
          "note: `rack::Slot` and `rack::SLOT` would both be +SLOT+ in Lisp; `rack::Slot` is, and `rack::SLOT` is +SLOT+~2")
         #(1048576 1000000 1024 1000 1 2 5 6)
         (1048576 1000000 1024 1000 1 2)
         (5 6)))

(check "a function and a field's accessor that would have one name: the function has it, whichever is written first"
       (cl:list (said-of "
#[derive(Clone, Copy)]
struct Berth { x: i32, deep: bool }
fn berth_x(b: &Berth) -> i32 { b.x * 10 }
fn sounded(x: i32) -> Berth { Berth { x, deep: x > 3 } }
fn both(b: Berth) -> (i32, i32, bool) { (b.x, berth_x(&b), b.deep) }" "TY-NAMES-FIELD")
                (let ((berth (call-of "TY-NAMES-FIELD" "SOUNDED" 4)))
                  (cl:list (call-of "TY-NAMES-FIELD" "BERTH-X" berth)
                           (call-of "TY-NAMES-FIELD" "BERTH-X~2" berth)
                           (call-of "TY-NAMES-FIELD" "BERTH-DEEP" berth)
                           (call-of "TY-NAMES-FIELD" "BOTH" berth)
                           (call-of "TY-NAMES-FIELD" "BERTH-X"
                                    (call-of "TY-NAMES-FIELD" "MAKE-BERTH" :x 7 :deep nil)))))
       '(("note: `berth_x` and `Berth.x` would both be BERTH-X in Lisp; `berth_x` is, and `Berth.x` is BERTH-X~2")
         (40 4 t #(4 40 t) 70)))

(check "what is compiled keeps its name: a function that comes later for the name of an accessor moves aside"
       (progn
         (rust:eval "
#[derive(Clone, Copy)] struct Quay { length: u32 }
fn long(q: Quay) -> bool { q.length > 100 }" :package "TY-NAMES-LATER")
         (let ((quay (call-of "TY-NAMES-LATER" "MAKE-QUAY" :length 120)))
           (cl:list (said-of "fn quay_length(q: Quay) -> u32 { q.length + 1 }
                              fn longer(q: Quay) -> u32 { quay_length(q) }" "TY-NAMES-LATER")
                    (call-of "TY-NAMES-LATER" "LONG" quay)
                    (call-of "TY-NAMES-LATER" "QUAY-LENGTH" quay)
                    (call-of "TY-NAMES-LATER" "QUAY-LENGTH~2" quay)
                    (call-of "TY-NAMES-LATER" "LONGER" quay)
                    ;; and the struct, compiled again, has the accessor that it had
                    (said-of "#[derive(Clone, Copy)] struct Quay { length: u32 }" "TY-NAMES-LATER")
                    (call-of "TY-NAMES-LATER" "QUAY-LENGTH" quay)
                    (call-of "TY-NAMES-LATER" "LONGER" quay))))
       '(("note: `Quay.length` and `quay_length` would both be QUAY-LENGTH in Lisp; `Quay.length` is, and `quay_length` is QUAY-LENGTH~2")
         t 120 121 121 () 120 121))

(check "two fields of one struct that would have one keyword have one each in the constructor that Lisp calls, and so have two of one variant"
       (cl:list (said-of "
struct Sounding { fathoms: u32, Fathoms: u32 }
enum Fix { Taken { bearing: u16, Bearing: u16 }, Lost }
fn spread(s: &Sounding) -> u32 { s.Fathoms - s.fathoms }
fn swing(f: &Fix) -> u16 {
    match f { Fix::Taken { bearing, Bearing } => Bearing - bearing, Fix::Lost => 0 }
}" "TY-NAMES-KEYS")
                (cl:list (call-of "TY-NAMES-KEYS" "SPREAD"
                                  (call-of "TY-NAMES-KEYS" "MAKE-SOUNDING" :fathoms 3 :fathoms~2 30))
                         (call-of "TY-NAMES-KEYS" "SWING"
                                  (call-of "TY-NAMES-KEYS" "MAKE-FIX-TAKEN" :bearing 90 :bearing~2 270))
                         (sb-introspect:function-lambda-list
                          (find-symbol "MAKE-SOUNDING" "TY-NAMES-KEYS")))
                ;; (a struct of the same name in a module is another struct: its field has the plain keyword)
                (progn (rust:eval "mod deep {
    pub struct Sounding { pub Fathoms: u32 }
    pub fn doubled(s: &Sounding) -> u32 { s.Fathoms * 2 }
}" :package "TY-NAMES-KEYS")
                       (call-of "TY-NAMES-KEYS.DEEP" "DOUBLED"
                                (call-of "TY-NAMES-KEYS.DEEP" "MAKE-SOUNDING" :fathoms 9)))
                ;; (compiled again with its fields the other way round, each keeps its keyword)
                (said-of "struct Sounding { Fathoms: u32, fathoms: u32 }
                          fn spread(s: &Sounding) -> u32 { s.Fathoms - s.fathoms }" "TY-NAMES-KEYS")
                (call-of "TY-NAMES-KEYS" "SPREAD"
                         (call-of "TY-NAMES-KEYS" "MAKE-SOUNDING" :fathoms 4 :fathoms~2 44)))
       (cl:list '("note: `Sounding.fathoms` and `Sounding.Fathoms` would both be SOUNDING-FATHOMS in Lisp; `Sounding.fathoms` is, and `Sounding.Fathoms` is SOUNDING-FATHOMS~2"
                  "note: `Fix::Taken.bearing` and `Fix::Taken.Bearing` would both be FIX-TAKEN-BEARING in Lisp; `Fix::Taken.bearing` is, and `Fix::Taken.Bearing` is FIX-TAKEN-BEARING~2"
                  "note: `Sounding.fathoms` and `Sounding.Fathoms` would both be :FATHOMS in Lisp; `Sounding.fathoms` is, and `Sounding.Fathoms` is :FATHOMS~2"
                  "note: `Fix::Taken.bearing` and `Fix::Taken.Bearing` would both be :BEARING in Lisp; `Fix::Taken.bearing` is, and `Fix::Taken.Bearing` is :BEARING~2")
                (cl:list 27 180 (cl:list '&key (find-symbol "FATHOMS" "TY-NAMES-KEYS")
                                         (find-symbol "FATHOMS~2" "TY-NAMES-KEYS")))
                18
                '("note: `Sounding.fathoms` and `Sounding.Fathoms` would both be SOUNDING-FATHOMS in Lisp; `Sounding.fathoms` is, and `Sounding.Fathoms` is SOUNDING-FATHOMS~2"
                  "warning: `Sounding` was redefined with a different shape; values made from the old definition are now obsolete, and its methods must be compiled again"
                  "note: `Sounding.fathoms` and `Sounding.Fathoms` would both be :FATHOMS in Lisp; `Sounding.fathoms` is, and `Sounding.Fathoms` is :FATHOMS~2")
                40))

(check "a struct with a type parameter has no accessor of its own, only what is made from it has: a function may have the name, and nothing is said of it"
       (cl:list (said-of "
struct Hatch<T> { cover: T }
fn hatch_cover(h: &Hatch<u8>) -> u8 { h.cover + 1 }
enum Slot<T> { Full { held: T }, Empty }
fn slot_full_held(s: &Slot<u8>) -> u8 {
    match s { Slot::Full { held } => *held, Slot::Empty => 0 }
}
fn stow(held: u8) -> Slot<u8> { Slot::Full { held } }" "TY-NAMES-TEMPLATE")
                (let ((hatch (call-of "TY-NAMES-TEMPLATE" "MAKE-HATCH<U8>" :cover 4)))
                  (cl:list (call-of "TY-NAMES-TEMPLATE" "HATCH-COVER" hatch)
                           (call-of "TY-NAMES-TEMPLATE" "HATCH<U8>-COVER" hatch)
                           (call-of "TY-NAMES-TEMPLATE" "SLOT-FULL-HELD"
                                    (call-of "TY-NAMES-TEMPLATE" "STOW" 6))))
                ;; and when the function comes later, it has the plain name as well
                (progn (rust:eval "struct Davit<T> { load: T }" :package "TY-NAMES-TEMPLATE")
                       (said-of "fn davit_load(d: &Davit<u16>) -> u16 { d.load * 2 }" "TY-NAMES-TEMPLATE"))
                (call-of "TY-NAMES-TEMPLATE" "DAVIT-LOAD"
                         (call-of "TY-NAMES-TEMPLATE" "MAKE-DAVIT<U16>" :load 21))
                (find-symbol "DAVIT-LOAD~2" "TY-NAMES-TEMPLATE"))
       '(() (5 4 6) () 42 nil))

(check "a form that is compiled takes with it what each of its things is called, where that is the plain name as well"
       (let* ((*package* (make-package "TY-NAMES-KEPT" :use '(:cl)))
              (expansion (handler-bind ((warning #'muffle-warning))
                           (macroexpand-1 '(rust:rust "
struct Spar { length: u8 }
fn spar_length(s: &Spar) -> u8 { s.length + 1 }"))))
              ;; (progn (eval-when (:load-toplevel) (declare-source source package 'names)) ...)
              (said (third (second expansion)))
              (names (second (fourth said))))
         (cl:list (first said) (third said)
                  (cdr (assoc '((:function :package "TY-NAMES-KEPT") "spar_length" "SPAR-LENGTH")
                              names :test #'equal))
                  (cdr (assoc '((:function :package "TY-NAMES-KEPT") "Spar.length" "SPAR-LENGTH")
                              names :test #'equal))
                  (cdr (assoc '((:type :package "TY-NAMES-KEPT") "Spar" "SPAR") names :test #'equal))))
       '(clrust::declare-source "TY-NAMES-KEPT" "SPAR-LENGTH" "SPAR-LENGTH~2" "SPAR"))

(check "the constructor and the predicate that are made for people give their names up to a function of the program's"
       (cl:list (said-of "
struct Gantry { reach: u32 }
fn make_gantry(reach: u32) -> Gantry { Gantry { reach: reach * 2 } }
fn gantry_p(g: &Gantry) -> bool { g.reach > 10 }
fn reach(g: &Gantry) -> u32 { g.reach }" "TY-NAMES-MADE")
                (let ((made (call-of "TY-NAMES-MADE" "MAKE-GANTRY" 3))
                      (built (call-of "TY-NAMES-MADE" "MAKE-GANTRY~2" :reach 30)))
                  (cl:list (call-of "TY-NAMES-MADE" "REACH" made)
                           (call-of "TY-NAMES-MADE" "REACH" built)
                           (call-of "TY-NAMES-MADE" "GANTRY-P" made)
                           (call-of "TY-NAMES-MADE" "GANTRY-P~2" made)
                           (call-of "TY-NAMES-MADE" "GANTRY-P~2" 6))))
       '(("note: `gantry_p` and the predicate of `Gantry` would both be GANTRY-P in Lisp; `gantry_p` is, and the predicate of `Gantry` is GANTRY-P~2"
          "note: `make_gantry` and the constructor of `Gantry` would both be MAKE-GANTRY in Lisp; `make_gantry` is, and the constructor of `Gantry` is MAKE-GANTRY~2")
         (6 30 nil t nil)))

(check "and to one that comes later: then the struct says so when it is next compiled"
       (progn
         (rust:eval "struct Derrick { load: u32 }" :package "TY-NAMES-MADE-LATER")
         (let ((first (call-of "TY-NAMES-MADE-LATER" "MAKE-DERRICK" :load 5)))
           (cl:list (said-of "fn make_derrick() -> Derrick { Derrick { load: 9 } }
                              fn load(d: &Derrick) -> u32 { d.load }" "TY-NAMES-MADE-LATER")
                    (call-of "TY-NAMES-MADE-LATER" "LOAD" first)
                    (call-of "TY-NAMES-MADE-LATER" "LOAD" (call-of "TY-NAMES-MADE-LATER" "MAKE-DERRICK"))
                    (said-of "struct Derrick { load: u32 }" "TY-NAMES-MADE-LATER")
                    (call-of "TY-NAMES-MADE-LATER" "LOAD"
                             (call-of "TY-NAMES-MADE-LATER" "MAKE-DERRICK~2" :load 12)))))
       '(("warning: `fn load` takes over the name LOAD in the package TY-NAMES-MADE-LATER; to call Lisp's own LOAD there, write cl:load")
         5 9
         ("note: `make_derrick` and the constructor of `Derrick` would both be MAKE-DERRICK in Lisp; `make_derrick` is, and the constructor of `Derrick` is MAKE-DERRICK~2")
         12))

(check "two types that would have one name are two types, and what is made for the second is named after it"
       (cl:list (said-of "
struct HttpPilot { port: u16 }
struct HTTPPilot { port: u16, spare: u16 }
impl HttpPilot { fn hail(&self) -> String { format!(\"pilot on {}\", self.port) } }
impl HTTPPilot { fn hail(&self) -> String { format!(\"PILOT on {} or {}\", self.port, self.spare) } }
trait Sound { fn sound(&self) -> u16; }
impl Sound for HttpPilot { fn sound(&self) -> u16 { self.port } }
impl Sound for HTTPPilot { fn sound(&self) -> u16 { self.spare } }" "TY-NAMES-TYPES")
                (let ((one (call-of "TY-NAMES-TYPES" "MAKE-HTTP-PILOT" :port 80))
                      (two (call-of "TY-NAMES-TYPES" "MAKE-HTTP-PILOT~2" :port 443 :spare 8443)))
                  (cl:list (type-of one) (type-of two)
                           (call-of "TY-NAMES-TYPES" "HTTP-PILOT.HAIL" one)
                           (call-of "TY-NAMES-TYPES" "HTTP-PILOT~2.HAIL" two)
                           (call-of "TY-NAMES-TYPES" "HTTP-PILOT-PORT" one)
                           (call-of "TY-NAMES-TYPES" "HTTP-PILOT~2-PORT" two)
                           (call-of "TY-NAMES-TYPES" "SOUND.SOUND" one)
                           (call-of "TY-NAMES-TYPES" "SOUND.SOUND" two)
                           (call-of "TY-NAMES-TYPES" "HTTP-PILOT-P" two)
                           (call-of "TY-NAMES-TYPES" "HTTP-PILOT~2-P" two))))
       (cl:list '("note: `HttpPilot` and `HTTPPilot` would both be HTTP-PILOT in Lisp; `HttpPilot` is, and `HTTPPilot` is HTTP-PILOT~2")
                (cl:list (find-symbol "HTTP-PILOT" "TY-NAMES-TYPES") (find-symbol "HTTP-PILOT~2" "TY-NAMES-TYPES")
                         "pilot on 80" "PILOT on 443 or 8443" 80 443 80 8443 nil t)))

(check "two functions, two methods and two functions of a trait that would have one name are two each"
       (cl:list (said-of "
fn tide_table() -> u8 { 1 }
fn tideTable() -> u8 { 2 }
struct Winch { turns: u8 }
impl Winch {
    fn haul_in(&self) -> u8 { self.turns + 1 }
    fn haulIn(&self) -> u8 { self.turns + 100 }
}
trait Rig { fn set_sail(&self) -> u8;  fn setSail(&self) -> u8; }
impl Rig for Winch {
    fn set_sail(&self) -> u8 { self.turns * 2 }
    fn setSail(&self) -> u8 { self.turns * 3 }
}
fn all() -> (u8, u8, u8, u8, u8, u8) {
    let w = Winch { turns: 2 };
    (tide_table(), tideTable(), w.haul_in(), w.haulIn(), w.set_sail(), w.setSail())
}" "TY-NAMES-FNS")
                (call-in "TY-NAMES-FNS" "ALL")
                (let ((winch (call-of "TY-NAMES-FNS" "MAKE-WINCH" :turns 5)))
                  (mapcar (lambda (name) (call-of "TY-NAMES-FNS" name winch))
                          '("WINCH.HAUL-IN" "WINCH.HAUL-IN~2" "RIG.SET-SAIL" "RIG.SET-SAIL~2")))
                (cl:list (call-in "TY-NAMES-FNS" "TIDE-TABLE") (call-in "TY-NAMES-FNS" "TIDE-TABLE~2")))
       '(("note: `tide_table` and `tideTable` would both be TIDE-TABLE in Lisp; `tide_table` is, and `tideTable` is TIDE-TABLE~2"
          "note: `Rig::set_sail` and `Rig::setSail` would both be RIG.SET-SAIL in Lisp; `Rig::set_sail` is, and `Rig::setSail` is RIG.SET-SAIL~2"
          "note: `Winch::haul_in` and `Winch::haulIn` would both be WINCH.HAUL-IN in Lisp; `Winch::haul_in` is, and `Winch::haulIn` is WINCH.HAUL-IN~2")
         #(1 2 3 102 4 6)
         (6 105 10 15)
         (1 2)))

(check "a program that is compiled again has the names that it had"
       (let ((source "
struct Mast { height: u32 }
fn mast_height(m: &Mast) -> u32 { m.height + 1 }
enum Flag { Up, UP }
fn flags() -> (Flag, Flag) { (Flag::Up, Flag::UP) }
fn both() -> (u32, u32) { let m = Mast { height: 30 }; (m.height, mast_height(&m)) }"))
         (let* ((first (said-of source "TY-NAMES-AGAIN"))
                (names (functions-named "MAST" "TY-NAMES-AGAIN"))
                (again (said-of source "TY-NAMES-AGAIN")))
           (cl:list (equal first again) (cl:length first)
                    names (equal names (functions-named "MAST" "TY-NAMES-AGAIN"))
                    (call-in "TY-NAMES-AGAIN" "BOTH") (call-in "TY-NAMES-AGAIN" "FLAGS"))))
       '(t 2 ("MAST-HEIGHT" "MAST-HEIGHT~2" "MAST-P") t #(30 31) #(:up :up~2)))

(check "a program that is refused takes no name: what comes after it has the names that it would have had"
       (cl:list (first-error "struct Spar { girth: u32 }
                              fn spar_girth(s: &Spar) -> u32 { s.girth + true }" "TY-NAMES-UNDONE")
                (said-of "struct Spar { girth: u32 }
                          fn girth(s: &Spar) -> u32 { s.girth }" "TY-NAMES-UNDONE")
                (call-of "TY-NAMES-UNDONE" "SPAR-GIRTH" (call-of "TY-NAMES-UNDONE" "MAKE-SPAR" :girth 8))
                ;; (the name that the accessor had while the function was there is nothing's)
                (let ((aside (find-symbol "SPAR-GIRTH~2" "TY-NAMES-UNDONE")))
                  (and aside (fboundp aside))))
       '("error[E0277]: cannot add `bool` to `u32`" () 8 nil))

(check "nothing is said about a Lisp name where nobody is there to call it by that name"
       (let ((clrust::*lisp-callers* nil))
         (cl:list (said-of "struct Buoy { lit: bool }
                            fn buoy_lit(b: &Buoy) -> bool { !b.lit }
                            fn reverse(n: u8) -> u8 { 255 - n }" "TY-NAMES-UNSAID")
                  (call-of "TY-NAMES-UNSAID" "BUOY-LIT" (call-of "TY-NAMES-UNSAID" "MAKE-BUOY" :lit t))
                  (call-of "TY-NAMES-UNSAID" "BUOY-LIT~2" (call-of "TY-NAMES-UNSAID" "MAKE-BUOY" :lit t))
                  (call-of "TY-NAMES-UNSAID" "REVERSE" 5)))
       '(() nil t 250))

(check "constants of one name in two types, two modules or two functions are each their own, and one can be made again"
       (progn
         (rust:eval "
struct Tank;  struct Hold;
impl Tank { const LIMIT: u32 = 3; }
impl Hold { const LIMIT: u32 = 40; }
mod fore { pub const LIMIT: u32 = 500; pub static MARK: u32 = 1; }
mod aft { pub const LIMIT: u32 = 6_000; pub static MARK: u32 = 2; }
const LIMIT: u32 = 70_000;
static MARK: u32 = 4;
fn port() -> u32 { const LIMIT: u32 = 800_000; LIMIT }
fn starboard() -> u32 { const LIMIT: u32 = 9_000_000; LIMIT }
fn limits() -> u32 { Tank::LIMIT + Hold::LIMIT + fore::LIMIT + aft::LIMIT + LIMIT + port() + starboard() }
fn marks() -> u32 { fore::MARK + aft::MARK + MARK }" :package "TY-NAMES-APART")
         (cl:list (call-in "TY-NAMES-APART" "LIMITS") (call-in "TY-NAMES-APART" "MARKS")
                  (first-error "const LIMIT: u32 = 1;  impl Tank { const LIMIT: u32 = 2; }" "TY-NAMES-APART")
                  (call-in "TY-NAMES-APART" "LIMITS")))
       '(9876543 7 :compiled 9806543))

;;; A `self` where there is nothing for it to be.

(check "a function that is declared inside a method has no `self` of its own, and that is what is said"
       (cl:list (first-error "
struct Hull { beam: u32 }
impl Hull {
    fn wide(&self) -> bool {
        fn beam(&self) -> u32 { self.beam }
        self.beam > 3
    }
}" "SELF-STRAY")
                (first-error "fn adrift(mut self: Box<u8>, by: u32) -> u32 { self.len() + by }" "SELF-STRAY")
                (first-error "extern \"Lisp\" { fn length(&self) -> usize; }" "SELF-STRAY"))
       '("error: `self` parameter is only allowed in associated functions"
         "error: `self` parameter is only allowed in associated functions"
         "error: `self` parameter is only allowed in associated functions"))

(check "an impl and a trait that a function declares give their methods a `self`, and a function beside them needs none"
       (progn
         (rust:eval "
fn hauled() -> u32 {
    struct Winch { turns: u32 }
    impl Winch {
        fn wound(&self) -> u32 {
            fn twice(n: u32) -> u32 { n * 2 }
            twice(self.turns)
        }
    }
    trait Slack { fn slack(&mut self, by: u32) -> u32; fn held(self: &Self) -> bool { true } }
    impl Slack for Winch {
        fn slack(&mut self, by: u32) -> u32 { self.turns -= by; self.turns }
    }
    let mut winch = Winch { turns: 5 };
    if winch.held() { winch.wound() + winch.slack(2) } else { 0 }
}" :package "SELF-KEPT")
         (funcall (find-symbol "HAULED" "SELF-KEPT")))
       13)

;;; A file that is not UTF-8 is no Rust.

(defun not-utf-8 (name before after)
  "Write the file NAME of the scratch directory: the text BEFORE, the one
byte 233, which is how Latin-1 writes an e with an acute accent and is no
UTF-8, and the text AFTER. => where it is."
  (let ((path (scratch name)))
    (ensure-directories-exist path)
    (apply #'write-octets-to path
           (append (map 'cl:list #'char-code before) '(233) (map 'cl:list #'char-code after)))
    path))

(check "a file that is not UTF-8 is turned down in rustc's words, whoever asks for it"
       (let ((file (not-utf-8 "latin/menu.rs" "fn main() { println!(\"caf" (format nil "\"); }~%"))))
         (flet ((said (thunk)
                  (handler-case (progn (funcall thunk) :read)
                    (error (e) (princ-to-string e)))))
           (cl:list (equal (said (lambda () (rust:load file :package "NOT-UTF-8")))
                           (format nil "couldn't read `~A`: stream did not contain valid UTF-8"
                                   (namestring file)))
                    (equal (said (lambda () (clrust::read-file file)))
                           (format nil "couldn't read `~A`: stream did not contain valid UTF-8"
                                   (namestring file))))))
       '(t t))

(check "and so is the file of a module, where the module is declared"
       (let ((outer (scratch "latin/outer.rs")))
         (not-utf-8 "latin/hold.rs" "pub fn tons() -> u32 { 4 } // caf" (format nil "~%"))
         (with-open-file (out outer :direction :output :if-exists :supersede)
           (format out "fn empty() -> u32 { 0 }~%mod hold;~%fn main() { println!(\"{}\", hold::tons() + empty()); }~%"))
         (handler-case (progn (rust:load outer :package "NOT-UTF-8-WITHIN") :read)
           (rust:rust-compile-error (e)
             (let ((text (princ-to-string e)))
               (cl:list (type-of e)
                        (subseq text 0 (position #\Newline text))
                        (clrust::compile-error-line e) (clrust::compile-error-col e))))))
       (cl:list 'rust:rust-compile-error
                (format nil "error: couldn't read `~A`: stream did not contain valid UTF-8"
                        (sb-ext:native-namestring (scratch "latin/hold.rs")))
                2 1))

;;; (This one is the last: from here on `list` is Rust's, in this package.)

(check "a Rust fn does not clobber the Lisp function of the same name"
       (progn (handler-bind ((warning #'muffle-warning))
                (let ((*error-output* (make-broadcast-stream)))
                  (rust:eval "fn list(n: i32) -> i32 { n }" :package :clrust-interop-test)))
              (list (funcall (find-symbol "LIST" :clrust-interop-test) 5) (cl:list 5)))
       '(5 (5)))

;;; ------------------------------------------------------------------
;;; The ownership checks. (They come after the one that was the last: so
;;; `list` is Rust's here, and Lisp's is written cl:list.)

(defpackage :clrust-interop-sweep (:use :cl))

(defun suite-programs ()
  "The valid programs of the suite, and the examples: every file that rustc
and clrust are both to compile."
  (let ((tests (make-pathname :name nil :type nil :version nil
                              :defaults (or *load-truename* *default-pathname-defaults*))))
    (loop for where in '("*.rs" "unit/*.rs" "files/*.rs" "../examples/*.rs" "../bench/*.rs")
          append (directory (merge-pathnames where tests)))))

;;; The checker of moves and the code generator each decide what is moved.
;;; Where the first says that a place is moved out of, and the second writes
;;; it out as a value that stays, the place is dropped twice: once by whoever
;;; was given the value, and once by its owner. *TAKEN-CHECKED* is told of
;;; each such place, and whether the two agreed about it.
(check "what the checker of moves has as moved, the code generator moves: in every program of the suite"
       (let ((programs (suite-programs))
             (agreed 0)
             (disagreed '()))
         (dolist (file programs)
           (let ((clrust::*taken-checked*
                   (lambda (node taken)
                     (if taken
                         (incf agreed)
                         (pushnew (cl:list (file-namestring file) node) disagreed :test #'equal)))))
             (ignore-errors
              (handler-bind ((warning #'muffle-warning))
                (let ((*error-output* (make-broadcast-stream)))
                  (with-output-to-string (out)
                    (rust:expand (uiop:read-file-string file)
                                 :package :clrust-interop-sweep :stream out :file file)))))))
         ;; (it is asked of many places, and of none do they differ)
         (cl:list (> (length programs) 250) (> agreed 200) (reverse disagreed)))
       '(t t ()))

;;; A struct that an `impl` makes Copy is copied where it is used again. Of a
;;; struct, a Lisp that loads a compiled file knows what the file says: so
;;; the file has to say that as well.
(rust:rust "
use std::marker::PhantomData;

#[derive(Clone)]
struct OwnPail<T> { holds: T }
impl<T: Copy> Copy for OwnPail<T> {}

struct OwnPeg<T> { at: usize, of: PhantomData<T> }
impl<T> Clone for OwnPeg<T> { fn clone(&self) -> Self { *self } }
impl<T> Copy for OwnPeg<T> {}

fn own_pails() -> i32 {
    let pail = OwnPail { holds: 3 };
    let mut other = pail;
    other.holds += 1;
    let name = OwnPail { holds: String::from(\"moved\") };
    let given = name;
    pail.holds * 10 + other.holds + given.holds.len() as i32 * 100
}

fn own_pegs() -> usize {
    let peg: OwnPeg<String> = OwnPeg { at: 3, of: PhantomData };
    let mut other = peg;
    other.at += 1;
    peg.at * 10 + other.at
}
")

(check "a struct that an `impl` makes Copy is one in what a compiled file says of it"
       (flet ((said (name)
                (let ((adt (clrust::find-adt (find-symbol name :clrust-interop-test))))
                  (and adt (getf (second (second (clrust::adt-registration adt))) :copy)))))
         (cl:list (own-pails) (own-pegs)
                  (said "OWN-PAIL<I32>") (said "OWN-PAIL<STRING>") (said "OWN-PEG<STRING>")))
       '(534 34 t nil t))

;;; ------------------------------------------------------------------
;;; The checks of the driver and the system
;;;
;;; (They come after the last of the rest, whose package has Rust functions
;;; by now where Lisp had `list`, `labels` and more: so these are written in
;;; a package of their own, and their Rust goes into others again.)

(defpackage :clrust-system-checks
  (:use :cl)
  (:import-from :clrust-interop-test #:check))
(in-package :clrust-system-checks)

(defpackage :clrust-system-test (:use :cl))

(defun said-lines (text)
  "The lines of TEXT that say something."
  (remove "" (uiop:split-string text :separator '(#\Newline)) :test #'string=))

(defun system-eval (source &optional (package :clrust-system-test))
  (handler-bind ((warning #'muffle-warning))
    (rust:eval source :package package)))

;;; A macro that is written in Lisp hands back what is no syntax tree. That
;;; is the macro's mistake: it is told which node is wrong, and how, where the
;;; macro was called (docs/adr/0020).

(rust:define-rust-macro half_rigged (x) `(:binary :mul ,x))
(rust:define-rust-macro no_rig (x) (declare (ignore x)) 42)
(rust:define-rust-macro let_rig (x) `(:let (:p-bind "slack" nil nil nil) nil ,x nil))
(rust:define-rust-macro odd_rig (x) `(:method-call ,x "pow" nil (:lit-int 2 nil)))
(rust:define-rust-macro full_rig (x) `(:method-call ,x "pow" nil ((:lit-int 2 nil))))

(defun refusal-said (source)
  "What compiling SOURCE says is wrong with it: the kind of condition, its
first line, and where it is said to be."
  (handler-case (progn (system-eval source) :compiled)
    (rust:rust-compile-error (e)
      (list (type-of e)
            (first (said-lines (princ-to-string e)))
            (list (clrust::compile-error-line e) (clrust::compile-error-col e))))))

(check "a macro that returns a node with a field too few is told which node, and what it is to have"
       (refusal-said "fn stay() -> i32 { half_rigged!(3) }")
       '(rust:rust-compile-error
         "error: macro `half_rigged!` returned what is no syntax tree: (:BINARY :MUL (:LIT-INT 3 NIL)) has 2 fields, where a :BINARY has 3: OP, LHS and RHS"
         (1 20)))

(check "one that returns no tree at all is told what it returned"
       (refusal-said (format nil "fn belay() -> i32 { 1 }~%fn stay() -> i32 { 1 + no_rig!(1) }"))
       '(rust:rust-compile-error
         "error: macro `no_rig!` returned what is no syntax tree: 42 stands where an expression is to be"
         (2 24)))

(check "a statement is no expression, which is what a macro stands for"
       (refusal-said "fn stay() -> i32 { let_rig!(3); 1 }")
       '(rust:rust-compile-error
         "error: macro `let_rig!` returned what is no syntax tree: (:LET (:P-BIND \"slack\" NIL NIL NIL) NIL (:LIT-INT 3 NIL) NIL) stands where an expression is to be"
         (1 20)))

(check "what is wrong inside the tree is said of the node that has it"
       (refusal-said "fn stay() -> i32 { odd_rig!(3i32) }")
       '(rust:rust-compile-error
         "error: macro `odd_rig!` returned what is no syntax tree: :LIT-INT stands where an expression is to be, in the ARGS of (:METHOD-CALL (:LIT-INT 3 :I32) \"pow\" NIL (:LIT-INT 2 NIL))"
         (1 20)))

(check "and the same tree with that put right is compiled"
       (system-eval "fn stay() -> i32 { full_rig!(3i32) } stay()")
       9)

(check "nothing of a program whose macro went wrong is kept, and the next is compiled"
       (list (refusal-said "fn spar() -> i32 { 2 } fn stay() -> i32 { no_rig!(1) }")
             (fboundp (find-symbol "SPAR" :clrust-system-test))
             (system-eval "fn spar() -> i32 { 2 } spar()"))
       '((rust:rust-compile-error
          "error: macro `no_rig!` returned what is no syntax tree: 42 stands where an expression is to be"
          (1 43))
         nil 2))

;;; What a macro is handed is the tree as the compiler has it by then, and
;;; an item in it has been placed in its module: the compiler has written in
;;; it where it is, and what its name is there. A macro hands such an item
;;; back as it is, and that is a tree like any other.

(rust:define-rust-macro same_rig (x) x)

(check "a macro may hand back what it was handed, with an item of any kind in it"
       (list (system-eval "fn hold_const() -> u8 { same_rig!({ const DRAFT: u8 = 3; DRAFT }) } hold_const()")
             (system-eval "fn hold_fn() -> u8 { same_rig!({ fn truck() -> u8 { 7 } truck() }) } hold_fn()")
             (system-eval "fn hold_struct() -> u8 { same_rig!({ struct Shed { pub(crate) bales: u8 } Shed { bales: 4 }.bales }) }
hold_struct()")
             (system-eval "fn hold_enum() -> u8 {
    same_rig!({ enum Tide { Ebb, Flood } match Tide::Flood { Tide::Ebb => 1, Tide::Flood => 2 } })
}
hold_enum()")
             (system-eval "fn hold_impl() -> u8 {
    same_rig!({ struct Buoy { n: u8 } impl Buoy { fn twice(&self) -> u8 { self.n * 2 } } Buoy { n: 5 }.twice() })
}
hold_impl()")
             (system-eval "fn hold_trait() -> u8 {
    same_rig!({
        trait Sounding { fn fathoms(&self) -> u8; }
        struct Lead;
        impl Sounding for Lead { fn fathoms(&self) -> u8 { 6 } }
        Lead.fathoms()
    })
}
hold_trait()")
             (system-eval "fn hold_alias() -> u8 { same_rig!({ type Knots = u8; let speed: Knots = 9; speed }) } hold_alias()")
             (system-eval "fn hold_static() -> u8 { same_rig!({ static BERTHS: u8 = 11; BERTHS }) } hold_static()")
             (system-eval "fn hold_use() -> u32 { same_rig!({ use std::cmp::max; max(12, 8) }) } hold_use()"))
       '(3 7 4 2 10 6 9 11 12))

(check "so it may in a generic function, in a method, and where a `thread_local!` is declared"
       (list (system-eval "fn hold_generic<T: Copy>(x: T) -> T { same_rig!({ fn pass<U: Copy>(y: U) -> U { y } pass(x) }) }
hold_generic(14u8)")
             (system-eval "struct Pontoon;
impl Pontoon { fn span(&self) -> u8 { same_rig!({ const SPAN: u8 = 15; SPAN }) } }
Pontoon.span()")
             (system-eval "fn hold_local() -> u8 {
    same_rig!({
        thread_local! { static WATCH: std::cell::Cell<u8> = std::cell::Cell::new(16); }
        WATCH.with(|w| w.get())
    })
}
hold_local()"))
       '(14 15 16))

(check "and in a program of several files, where each item has the text that it was read from as well"
       (progn
         (clrust-interop-test::write-text "sheave.rs"
                                          "pub fn deepest() -> u32 {"
                                          "    same_rig!({ use std::cmp::max; fn lowest() -> u32 { 4 } max(9, lowest()) })"
                                          "}")
         (rust:load (clrust-interop-test::write-text "tackle.rs" "mod sheave;"
                                                     "pub fn stowed() -> u32 { sheave::deepest() }")
                    :package "TACKLE")
         (funcall (find-symbol "STOWED" "TACKLE")))
       9)

;;; When it is the compiler that goes wrong: something in it signals a Lisp
;;; error, or it never comes back. (A macro is how these checks get at the
;;; compiler: UNRIGGED returns the tree that it was given, and leaves the
;;; checker something to do later that cannot be done.)

(rust:define-rust-macro unrigged (x) (clrust::defer (error "the rigging gave way")) x)
(rust:define-rust-macro bottomless (x) (labels ((down (n) (1+ (down (1+ n))))) (down 0)) x)

(defun internal-error-said (source)
  "What compiling SOURCE says of a mistake of the compiler's own: the kind of
condition it is, where its first line begins, where it is said to be, and
the first of its notes."
  (handler-case (progn (system-eval source) :compiled)
    (rust:rust-compile-error (e)
      (let ((text (princ-to-string e))
            (begins "error: internal compiler error: "))
        (list (type-of e)
              (and (uiop:string-prefix-p begins text) begins)
              (list (clrust::compile-error-line e) (clrust::compile-error-col e))
              (first (first (clrust::compile-error-notes e))))))))

(check "a Lisp error inside the compiler is the compiler's mistake, and says what it was compiling"
       (internal-error-said (format nil "fn belay() -> i32 { 1 }~%fn rig() -> i32 { unrigged!(1) }"))
       '(clrust::internal-compiler-error "error: internal compiler error: " (2 1)
         "this happened as the function `rig` was compiled"))

(check "a method is named with the impl it is in"
       (internal-error-said "struct Mast; impl Mast { fn step(&self) -> i32 { unrigged!(1) } }")
       '(clrust::internal-compiler-error "error: internal compiler error: " (1 26)
         "this happened as the function `step` of `impl Mast` was compiled"))

(check "statements that are in no item are called that"
       (internal-error-said "let slack = unrigged!(1);")
       '(clrust::internal-compiler-error "error: internal compiler error: " (nil nil)
         "this happened as the statements were compiled"))

(check "the compiler running out of stack is one too, and Lisp goes on"
       (let ((*error-output* (make-broadcast-stream)))
         (list (internal-error-said "fn rig() -> i32 { bottomless!(1) }")
               (system-eval "fn belay() -> i32 { 7 } belay()")))
       '((clrust::internal-compiler-error "error: internal compiler error: " (1 1)
          "this happened as the function `rig` was compiled")
         7))

(check "nothing of a program that the compiler could not get through is kept"
       (list (fboundp (find-symbol "RIG" :clrust-system-test))
             (internal-error-said "fn rig() -> i32 { 3 } rig()"))
       '(nil :compiled))

(check "at the command line it is said on standard error, and the status is rustc's for a mistake of its own"
       (let* ((said (make-string-output-stream))
              (status (let ((*error-output* said))
                        (clrust::call-with-exit-code
                         (lambda () (system-eval "fn slack() -> i32 { unrigged!(1) }") 0)))))
         (list status
               (and (find "error: internal compiler error: " (said-lines (get-output-stream-string said))
                          :test #'uiop:string-prefix-p)
                    t)))
       '(101 t))

;;; What Lisp signals may hold one of the compiler's own tables, and a trait
;;; leads to its impls, which lead to their types and back to traits. Printed
;;; whole, that is the compiler out of stack or of memory while it says what
;;; went wrong.

(rust:define-rust-macro snarled (x)
  (clrust::defer (error "the block jammed on ~S" (clrust::std-trait "Clone")))
  x)

(check "what Lisp says of one of the compiler's tables is cut short, however much the table leads to"
       (handler-case (progn (system-eval "fn rig() -> i32 { snarled!(1) }") :compiled)
         (rust:rust-compile-error (e)
           (let ((text (princ-to-string e)))
             (list (type-of e)
                   (and (search "internal compiler error: the block jammed on " text) t)
                   (< (length text) 2000)))))
       '(clrust::internal-compiler-error t t))

;;; A struct that is compiled again with other fields. SBCL will not give a
;;; structure class another shape without being told to go on, and offers
;;; two ways of going on only where its collector could read the old values
;;; as it reads the new ones: so not where a field of plain bits gives way
;;; to one that it has to follow.

(defvar *spars* 0)

(defun respar (before made after make)
  "What MAKE gives, Rust that makes a `Spar` and reads it, once `struct Spar`
AFTER has taken the place of `struct Spar` BEFORE, of which the value MADE
was made. Each time in a package of its own."
  (let ((package (make-package (format nil "CLRUST-SYSTEM-SPAR-~D" (incf *spars*)) :use '(:cl)))
        (*error-output* (make-broadcast-stream)))
    (handler-case
        (progn (system-eval (format nil "struct Spar ~A" before) package)
               (system-eval (format nil "let old = ~A;" made) package)
               (system-eval (format nil "struct Spar ~A" after) package)
               (system-eval make package))
      (serious-condition (c) (list :refused (type-of c))))))

(check "a struct of numbers can be given a field that the collector has to follow"
       (list (respar "{ a: u32 }" "Spar { a: 1 }"
                     "{ s: String, a: u32 }" "Spar { s: String::from(\"x\"), a: 2 }.a")
             (respar "{ a: u32 }" "Spar { a: 1 }"
                     "{ a: u32, s: String }" "Spar { a: 3, s: String::from(\"x\") }.a")
             (respar "{ a: u8, b: u16, c: u32 }" "Spar { a: 1, b: 2, c: 3 }"
                     "{ a: u8, b: u16, c: u32, v: Vec<u8> }" "Spar { a: 1, b: 2, c: 3, v: vec![4] }.v[0]")
             (respar "{ a: char }" "Spar { a: 'x' }"
                     "{ a: char, o: Option<String> }" "Spar { a: 'y', o: None }.a")
             (respar "(u32);" "Spar(1)"
                     "(String, u32);" "Spar(String::new(), 5).1"))
       '(2 3 4 #\y 5))

(check "and a number can give way to what is not one"
       (list (respar "{ x: f64 }" "Spar { x: 1.5 }"
                     "{ x: String }" "Spar { x: String::from(\"y\") }.x")
             (respar "{ a: u64 }" "Spar { a: 1 }"
                     "{ a: String }" "Spar { a: String::from(\"z\") }.a")
             (respar "{ a: i64 }" "Spar { a: 1 }"
                     "{ a: i128 }" "Spar { a: 2 }.a"))
       '("y" "z" 2))

(check "as the edits that were never refused still can be made"
       (list (respar "{ a: u32 }" "Spar { a: 1 }"
                     "{ a: u32, b: u32 }" "Spar { a: 2, b: 3 }.b")
             (respar "{ x: f64, y: f64 }" "Spar { x: 1.5, y: 2.5 }"
                     "{ y: f64 }" "Spar { y: 2.5 }.y")
             (respar "{ s: String }" "Spar { s: String::new() }"
                     "{ n: u8 }" "Spar { n: 2 }.n")
             (respar "{ n: u8 }" "Spar { n: 2 }"
                     ";" "{ let s = Spar; 7 }"))
       '(3 2.5d0 2 7))

;;; What is defined is defined all together, or not at all. Here a static is
;;; given its value by Lisp, which signals an error: and that is found out as
;;; the definitions are made, after a struct was given another shape and two
;;; functions were defined again, one of them with another signature.

(defpackage :clrust-system-yard (:use :cl))

(defun yard-eval (source)
  (let ((*error-output* (make-broadcast-stream)))
    (handler-case (system-eval source :clrust-system-yard)
      (rust:rust-compile-error (e)
        (let ((text (princ-to-string e)))
          (list :refused (subseq text 0 (position #\Newline text)))))
      (error (e) (list :signalled (princ-to-string e))))))

(yard-eval "struct Keel { feet: u32 }
            const fn laid() -> u32 { 1 }
            static SPAN: u32 = laid() + 2;
            fn mark() -> u32 { 40 }
            fn reach(k: &Keel) -> u32 { k.feet }")

(check "a program whose definitions cannot all be made"
       (yard-eval "struct Keel { name: String, feet: u32 }
                   const fn laid() -> u32 { 5 }
                   fn mark() -> String { String::from(\"twice\") }
                   static SPAN: u32 = laid() + lisp!(\"(error \\\"no tide table today\\\")\");
                   fn launched() -> u32 { 3 }")
       '(:signalled "no tide table today"))

(check "leaves the functions and the statics as they were"
       (list (yard-eval "laid() + SPAN + mark()")
             (yard-eval "launched()")
             (fboundp (find-symbol "LAUNCHED" :clrust-system-yard)))
       '(44 (:refused "error[E0425]: cannot find function `launched` in this scope") nil))

(check "and the struct with the fields it had, for the functions that were compiled with those"
       (list (yard-eval "reach(&Keel { feet: 7 })")
             (first (yard-eval "Keel { name: String::new(), feet: 7 }.feet")))
       '(7 :refused))

(check "a later program is none the worse for it"
       (yard-eval "struct Keel { name: String, feet: u32 }
                   const fn laid() -> u32 { 5 }
                   fn mark() -> String { String::from(\"thrice\") }
                   static SPAN: u32 = laid() + 2;
                   fn reach(k: &Keel) -> u32 { k.feet + k.name.len() as u32 + SPAN }
                   reach(&Keel { name: mark(), feet: 7 })")
       20)

;;; A function that is compiled again with another signature. What was
;;; compiled to call it was told what it takes and what it gives, and Lisp
;;; took that on trust: called the old way it would hand back something that
;;; is no Lisp object at all. So it is not called: what was compiled with the
;;; old signature says so, until it is compiled again.

(defpackage :clrust-system-wharf (:use :cl))

(defun wharf-eval (source)
  "What SOURCE gives; and, if anything was said meanwhile, the lines of that
which are neither the first of a warning nor where it is."
  (let* ((said (make-string-output-stream))
         (value (let ((*error-output* said))
                  (handler-case (rust:eval source :package :clrust-system-wharf)
                    (rust:rust-panic (p) (list :panicked (rust:panic-message p)))
                    (rust:rust-compile-error (e)
                      (let ((text (princ-to-string e)))
                        (list :refused (subseq text 0 (position #\Newline text))))))))
         (lines (remove-if-not (lambda (line) (uiop:string-prefix-p "warning: `" line))
                               (said-lines (get-output-stream-string said)))))
    (if lines (list value lines) value)))

(wharf-eval "fn fathoms() -> i32 { 12 }
             fn sounding() -> i32 { fathoms() + 1 }
             fn charted() -> i32 { let fathoms = 30; fathoms + 1 }
             struct Lead { line: i32 }
             impl Lead { fn cast(&self) -> i32 { self.line + fathoms() } }
             trait Sounded { fn depth(&self) -> i32; }
             impl Sounded for Lead { fn depth(&self) -> i32 { fathoms() * 2 } }
             fn all_told() -> i32 { sounding() + charted() }")

(check "before a signature changes"
       (wharf-eval "(sounding(), charted(), Lead { line: 1 }.cast(), Lead { line: 1 }.depth(), all_told())")
       #(13 31 13 24 44))

(check "the compiler says which functions were compiled to call it as it was"
       (wharf-eval "fn fathoms() -> String { String::from(\"twelve\") }")
       '(nil ("warning: `<Lead as Sounded>::depth` calls `fathoms` as it was: it has to be compiled again, and panics until it is"
              "warning: `Lead::cast` calls `fathoms` as it was: it has to be compiled again, and panics until it is"
              "warning: `sounding` calls `fathoms` as it was: it has to be compiled again, and panics until it is")))

(check "one of them says so when it is called, and hands nothing back"
       (wharf-eval "sounding()")
       '(:panicked "`fn sounding() -> i32` was compiled to call `fn fathoms() -> i32`, which is `fn fathoms() -> String` now: it has to be compiled again"))

(check "from Lisp too"
       (handler-case (funcall (find-symbol "SOUNDING" :clrust-system-wharf))
         (rust:rust-panic (p) (subseq (rust:panic-message p) 0 22)))
       "`fn sounding() -> i32`")

(check "so do a method, and a method of a trait"
       (list (wharf-eval "Lead { line: 1 }.cast()") (wharf-eval "Lead { line: 1 }.depth()"))
       '((:panicked "`fn Lead::cast(&self) -> i32` was compiled to call `fn fathoms() -> i32`, which is `fn fathoms() -> String` now: it has to be compiled again")
         (:panicked "`fn <Lead as Sounded>::depth(&self) -> i32` was compiled to call `fn fathoms() -> i32`, which is `fn fathoms() -> String` now: it has to be compiled again")))

(check "a function that only has a variable of that name goes on as it was"
       (wharf-eval "charted()") 31)

(check "and so does one that calls a function which has to be compiled again: that one says so"
       (wharf-eval "all_told()")
       '(:panicked "`fn sounding() -> i32` was compiled to call `fn fathoms() -> i32`, which is `fn fathoms() -> String` now: it has to be compiled again"))

(check "compiled again, a function calls it as it is"
       (list (wharf-eval "fn sounding() -> i32 { fathoms().len() as i32 + 1 }")
             (wharf-eval "sounding()")
             (wharf-eval "all_told()"))
       '(nil 7 38))

(check "when the signature is what it was again, so is what was compiled with that"
       (list (wharf-eval "fn fathoms() -> i32 { 15 }")
             (wharf-eval "Lead { line: 1 }.cast()")
             (wharf-eval "Lead { line: 1 }.depth()")
             (wharf-eval "sounding()"))
       '((nil ("warning: `sounding` calls `fathoms` as it was: it has to be compiled again, and panics until it is"))
         16 30
         (:panicked "`fn sounding() -> i32` was compiled to call `fn fathoms() -> String`, which is `fn fathoms() -> i32` now: it has to be compiled again")))

(check "a function that is given another body and the same signature leaves its callers alone"
       (list (wharf-eval "fn fathoms() -> i32 { 20 }")
             (wharf-eval "Lead { line: 1 }.cast()"))
       '(nil 21))

;;; Out of stack, under Lisp: the Lisp is not a Rust program's to end.

(system-eval "fn plumb(n: u64) -> u64 { if n == u64::MAX { 0 } else { plumb(n + 1) + 1 } }
              fn plumb_apart() -> bool { std::thread::spawn(|| plumb(0)).join().is_err() }
              fn plumb_named() -> bool {
                  let diver = std::thread::Builder::new().name(String::from(\"diver\"));
                  diver.spawn(|| plumb(0)).unwrap().join().is_err()
              }")

(check "a Rust function that runs out of stack under Lisp leaves Lisp its condition to handle"
       (let ((*error-output* (make-broadcast-stream)))
         (handler-case (clrust-system-test::plumb 0)
           (storage-condition () :for-lisp-to-handle)))
       :for-lisp-to-handle)

(defun overflow-said (function)
  "What FUNCTION returns, and what was said of a stack on standard error meanwhile."
  (let* ((said (make-string-output-stream))
         (value (let ((*error-output* said)) (funcall function))))
    (list value
          (remove-if-not (lambda (line) (search "overflowed" line))
                         (said-lines (get-output-stream-string said))))))

(check "a thread that Rust code started there ends as one that panicked, and says what rustc's says first"
       (overflow-said 'clrust-system-test::plumb-apart)
       '(t ("thread '<unknown>' has overflowed its stack")))

(check "by its name, if it has one"
       (overflow-said 'clrust-system-test::plumb-named)
       '(t ("thread 'diver' has overflowed its stack")))

;;; Several threads, one package: each compiles what is its own into it, and
;;; none is in the way of another. (What each defines has the thread's letter
;;; in its name: two threads that define one name would be another matter.)

(defpackage :clrust-system-quay (:use :cl))

(defun stevedore (letter rounds)
  "Compile ROUNDS small programs into the quay, each with a struct, a method
and a function of its own, and call the function. => what went wrong: a line
for each program that did not compile, or that gave the wrong answer"
  (let ((wrong '()))
    (dotimes (i rounds)
      (let ((source (format nil "struct Crate~A~D { tons: i32 }
                                 impl Crate~A~D { fn laden(&self) -> i32 { self.tons * 3 } }
                                 fn hoist_~A_~D(load: i32) -> i32 {
                                     let slings = vec![load, load + 2];
                                     slings.iter().map(|tons| Crate~A~D { tons: *tons }.laden()).sum()
                                 }
                                 hoist_~A_~D(~D)"
                            letter i letter i (string-downcase letter) i letter i
                            (string-downcase letter) i i)))
        (handler-case
            (let ((value (handler-bind ((warning #'muffle-warning))
                           (rust:eval source :package :clrust-system-quay))))
              (unless (eql value (+ (* 6 i) 6))
                (push (format nil "~A~D gave ~S" letter i value) wrong)))
          (serious-condition (c)
            (push (format nil "~A~D: ~A" letter i (first (said-lines (princ-to-string c))))
                  wrong)))))
    (nreverse wrong)))

(defun quayside (gangs rounds)
  "What went wrong when GANGS threads at once each compiled ROUNDS programs
into the one package."
  (let ((*error-output* (make-broadcast-stream)))
    (let ((threads (loop for gang below gangs
                         collect (let ((letter (string (code-char (+ (char-code #\A) gang)))))
                                   (sb-thread:make-thread (lambda () (stevedore letter rounds))
                                                          :name letter)))))
      (loop for thread in threads
            append (sb-thread:join-thread thread :default (list "a thread did not come back"))))))

(check "threads that compile into one package at once are not in each other's way"
       (quayside 8 20)
       '())

(check "and all that they defined is there afterwards"
       (list (rust:eval "hoist_a_19(1) + hoist_h_0(2) + CrateC4 { tons: 5 }.laden()"
                        :package :clrust-system-quay)
             (loop for letter across "ABCDEFGH"
                   count (loop for i below 20
                               always (fboundp (find-symbol (format nil "HOIST-~A-~D" letter i)
                                                            :clrust-system-quay)))))
       '(45 8))

(defun slipway (hands)
  "HANDS threads ask at one moment for the crate of a package that is not
there yet. => are all of them given a crate, and how many crates is that"
  (let* ((name (gensym "CLRUST-SYSTEM-SLIP"))
         (away nil)
         (threads (loop repeat hands
                        collect (sb-thread:make-thread
                                 (lambda ()
                                   (loop until away)
                                   (handler-case (clrust::crate-for name)
                                     (serious-condition (c) (princ-to-string c))))))))
    (setf away t)
    (let ((crates (mapcar #'sb-thread:join-thread threads)))
      (when (find-package name) (delete-package (find-package name)))
      (list (every (lambda (crate) (typep crate 'clrust::crate)) crates)
            (length (remove-duplicates crates))))))

(check "nor are threads that start a crate at the same moment: there is one crate of it"
       (remove-duplicates (loop repeat 40 collect (slipway 8)) :test #'equal)
       '((t 1)))

;;; What `expand` shows is Lisp that can be read: a variable of Rust's that is
;;; called `t`, `nil` or `pi` is not Lisp's constant of that name.

(defpackage :clrust-system-loft (:use :cl))

(defun read-back (source name)
  "Have `expand` write the Lisp of SOURCE, read that as the compiler's own
package reads it, and evaluate it. => what the function called NAME, which
SOURCE defines, then returns; or :UNREADABLE, if Lisp will not have it."
  (let* ((written (with-output-to-string (out)
                    (rust:expand source :package :clrust-system-loft :stream out)))
         (*package* (find-package :clrust))
         (forms (with-input-from-string (in written)
                  (loop for form = (read in nil in)
                        until (eq form in)
                        collect form)))
         (symbol (find-symbol name :clrust)))
    (unwind-protect
         (multiple-value-bind (function warnings failure)
             (let ((*error-output* (make-broadcast-stream)))
               (handler-bind ((warning #'muffle-warning))
                 (compile nil `(lambda () ,@forms (,symbol)))))
           (declare (ignore warnings))
           (if failure :unreadable (funcall function)))
      (fmakunbound symbol)
      (unintern symbol :clrust))))

(check "a variable named as one of Lisp's constants is written so that it reads back as a variable"
       (read-back "fn sailcloth() -> f64 { let t = 0.5; let pi = t * 2.0; let nil = t + pi; nil * 2.0 }"
                  "SAILCLOTH")
       3.0d0)

(check "and one named as nothing of Lisp's is written as plainly as before"
       (let ((written (with-output-to-string (out)
                        (rust:expand "fn bolt() -> i32 { let tack = 4; let t = tack; t + 1 }"
                                     :package :clrust-system-loft :stream out))))
         (list (and (search "(tack 4)" written) t)
               (and (search "(|t| tack)" written) t)))
       '(t t))

(in-package :clrust-interop-test)

;;; ------------------------------------------------------------------
;;; The checks of the front end: of how a program is read, where rustc has
;;; no say. (`list` is Rust's by now, in this package: Lisp's is `cl:list`.)

;;; What the parser knows of a node of the syntax tree, it keeps in tables
;;; beside the tree. A copy of a tree has to know all of it.

(check "every table that is keyed on a node of the syntax tree is in the register of them"
       (set-difference '(clrust::*call-sites* clrust::*hygiene* clrust::*defs-before*
                         clrust::*poisoned* clrust::*locs* clrust::*parenthesized* clrust::*ends*
                         clrust::*lifetimes* clrust::*item-home* clrust::*block-frames*
                         clrust::*rooted-paths* clrust::*literal-lints*)
                       clrust::*node-tables*)
       nil)

(check "the copy of a syntax tree has what the tree has, in every table of the register"
       (let* ((leaf (cl:list :lit 7))
              (branch (cl:list :call "f" leaf))
              (tree (cl:list :block branch))
              (nodes (cl:list tree branch leaf)))
         (dolist (name clrust::*node-tables*)
           (dolist (node nodes)
             (setf (gethash node (symbol-value name)) (cons name node))))
         (let* ((copy (clrust::copy-ast tree))
                (copies (cl:list copy (second copy) (third (second copy)))))
           (cl:list (equal copy tree)
                    (notany #'eq copies nodes)
                    (loop for name in clrust::*node-tables*
                          always (loop for node in nodes
                                       for twin in copies
                                       always (equal (gethash twin (symbol-value name))
                                                     (cons name node)))))))
       '(t t t))

;;; What the compiler asks itself about types while it compiles a program is
;;; of no use after that. It was kept once, 80 MB of it for a program of ten
;;; thousand lines, in the Lisp and in every executable that was built there.

(check "nothing that types were compared with is left when a program is compiled"
       (progn
         (rust:eval "trait SynMoored { fn moorings(&self) -> u32; }
impl<T: Copy> SynMoored for Vec<T> { fn moorings(&self) -> u32 { self.len() as u32 } }
impl SynMoored for str { fn moorings(&self) -> u32 { 1 } }
vec![4u8, 2].moorings() + \"bow\".moorings()"
                    :package :clrust-interop-test)
         (length clrust::*tvs*))
       0)

(check "`dbg!` that a macro wrote in a generic fn names the line of the call, as it does in any fn"
       (flet ((said (source)
                (let ((text (with-output-to-string (*error-output*)
                              (rust:eval source :package :clrust-interop-test))))
                  (subseq text 0 (position #\Space text)))))
         (cl:list (said "macro_rules! syn_probe { ($e:expr) => { dbg!($e) }; }
fn syn_twice<T: Copy + std::fmt::Debug>(item: T) -> (T, T) {
    let seen = syn_probe!(item);
    (seen, item)
}
syn_twice(4u8);")
                  (said "fn syn_thrice(item: u8) -> (u8, u8, u8) {
    let seen = syn_probe!(item);
    (seen, item, item)
}
syn_thrice(4u8);")))
       '("[3:16]" "[2:16]"))

;;; What a method is called on may be a pointer to a `Self`, `self: Rc<Self>`
;;; (tests/self_by_pointer.rs). Its Lisp function is then given the pointer: a
;;; Box is what is in it, and an Rc is a cell that Lisp makes one of.

(rust:eval "struct SynParcel { weight: u32 }
impl SynParcel {
    fn open(self: Box<Self>) -> u32 { self.weight }
    fn owners(self: &std::rc::Rc<Self>) -> usize { std::rc::Rc::strong_count(self) }
}
trait SynPosted { fn post(self: std::rc::Rc<Self>) -> u32; }
impl SynPosted for SynParcel { fn post(self: std::rc::Rc<Self>) -> u32 { self.weight + 1 } }"
           :package :clrust-interop-test)

(check "a method with a `self: Rc<Self>` is a Lisp function that is given the Rc"
       (let* ((parcel (make-syn-parcel :weight 7)) (rc (rust:make-rc parcel)))
         (cl:list (syn-parcel.open parcel) (syn-parcel.owners rc)
                  ;; (a generic function, which goes by what the Rc holds)
                  (syn-posted.post rc)
                  (typep #'syn-posted.post 'generic-function)))
       '(7 1 8 t))

(check "... and a type that leads to no `Self` is none for a `self`"
       (compile-error "struct SynCrate; impl SynCrate { fn open(self: Vec<Self>) {} }")
       "error[E0307]: invalid `self` parameter type: `Vec<SynCrate>`")

(check "... but a macro that only matches such a method, and leaves it out, is let be"
       (rust:eval "macro_rules! syn_unwritten { ($($item:item)*) => { 0u8 }; }
syn_unwritten! { struct SynCrate; impl SynCrate { fn open(self: Vec<Self>) {} } }"
                  :package :clrust-interop-test)
       0)

;;; The text of a file: rustc takes a byte-order mark off the front of it,
;;; makes every CR LF a plain line end, and leaves out a first line that is
;;; for whoever runs the file as a script.

(check "the text of a file is read without its mark, and with plain line ends"
       (let ((mark (code-char #xFEFF)) (cr (code-char 13)) (lf (code-char 10)))
         (cl:list (clrust::source-text (format nil "~Afn main() {~A~A}~A~A" mark cr lf cr lf))
                  ;; (a CR that no LF comes after is left where it is)
                  (clrust::source-text (format nil "let a~A= 1;~A~A~A" cr cr cr lf))
                  ;; (and a mark that is not the first thing is none)
                  (length (clrust::source-text (format nil " ~A" mark)))))
       (cl:list (format nil "fn main() {~%}~%")
                (format nil "let a~A= 1;~A~%" (code-char 13) (code-char 13))
                2))

(check "a first line that begins `#!` is for a script, and is left out: the other lines stay where they are"
       (mapcar #'clrust::source-text
               (cl:list (format nil "#!/usr/bin/env clrust~%fn main() {}~%")
                        (format nil "~A#!/usr/bin/env clrust~A~Afn main() {}~%"
                                (code-char #xFEFF) (code-char 13) (code-char 10))
                        "#!/bin/sh [not an attribute]"
                        (format nil "#! /* a comment /* in one */ [ */ env~%fn main() {}")))
       (cl:list (format nil "~%fn main() {}~%")
                (format nil "~%fn main() {}~%")
                ""
                (format nil "~%fn main() {}")))

(check "... but not if a `[` comes next, after white space and comments: that is an attribute"
       (let ((texts (cl:list "#![allow(unused)] fn main() {}"
                             (format nil "#!~%~%  [allow(unused)]~%fn main() {}")
                             (format nil "#! // a comment~% /* and /* two */ more */ [allow(unused)]"))))
         (equal (mapcar #'clrust::source-text texts) texts))
       t)

(check "a text that needs nothing done to it is handed back itself"
       (let ((text (format nil "fn main() {~%    println!(\"as it is\");~%}~%")))
         (eq (clrust::source-text text) text))
       t)

(check "a file from an editor on Windows that is a script as well runs as rustc would have it"
       (let ((cr-lf (cl:list 13 10)))
         (apply #'write-octets-to (scratch "syn_windows.rs")
                (append '(#xEF #xBB #xBF)
                        (loop for line in '("#!/usr/bin/env clrust"
                                            "pub fn syn_windows() -> (usize, u32, String) {"
                                            "    let two = \"one"
                                            "two\";"
                                            "    let joined = \"up \\"
                                            "                  and down\";"
                                            "    (two.len(), line!(), joined.to_string())"
                                            "}")
                              append (map 'cl:list #'char-code line)
                              append cr-lf)))
         (rust:load (scratch "syn_windows.rs") :package :clrust-interop-test)
         (multiple-value-list (rust:eval "syn_windows()" :package :clrust-interop-test)))
       (cl:list (vector 7 7 "up and down") "(usize, u32, String)"))

(check "the tests of such files still have their marks and their CR LF line ends"
       (flet ((marks (name)
                (with-open-file (in (merge-pathnames name (or *load-truename* *default-pathname-defaults*))
                                    :element-type '(unsigned-byte 8))
                  (let ((octets (make-array (file-length in) :element-type '(unsigned-byte 8))))
                    (read-sequence octets in)
                    (cl:list (equalp (subseq octets 0 3) #(#xEF #xBB #xBF))
                             (plusp (count 10 octets))
                             (= (count 13 octets) (count 10 octets)))))))
         (cl:list (marks "syn_text_crlf.rs") (marks "files/syn_ledger/mod.rs")))
       '((t t t) (t t t)))

;;; An escape that is wrong is a compile error, with rustc's words, wherever
;;; the text came from: never an error of Lisp's.

(check "an escape that is wrong is a compile error at the prompt too, and each is said"
       (cl:list (compile-errors "let syn_s = \"\\xZZ\";")
                (compile-errors "let syn_c = '\\u{110000}';")
                (compile-errors "let syn_t = (\"\\u{}\", b'\\u{41}', \"\\q\", '');"))
       '(("error: invalid character in numeric character escape: `Z`")
         ("error: invalid unicode character escape")
         ("error: empty unicode escape"
          "error: unicode escape in byte string"
          "error: unknown character escape: `q`"
          "error: empty character literal")))

(check "... and the lexer alone signals the first of them, where nothing keeps errors"
       (handler-case (progn (clrust::tokenize "\"\\u{d800}\" '\\xff'") :read)
         (rust:rust-compile-error (e) (clrust::compile-error-message e)))
       "invalid unicode character escape")

;;; How many lifetimes a type has is for its declaration to say, and a name
;;; means the declaration that is in sight where the name is written: not
;;; whatever had the name last, in another module, in another file, or on
;;; another line of the prompt (tests/syn_lifetimes_by_declaration.rs).

(check "what a type of one file holds is not forgotten when another file has a type of its name"
       (let ((lent (write-text "syn_bookmark.rs"
                               "mod syn_shelf {"
                               "    pub struct SynMarker<'p> {"
                               "        pub page: &'p str,"
                               "    }"
                               "    pub fn mark(page: &str) -> SynMarker {"
                               "        SynMarker { page }"
                               "    }"
                               "}"
                               "pub fn syn_marked() -> usize {"
                               "    let kept;"
                               "    {"
                               "        let page = String::from(\"the ninth leaf\");"
                               "        kept = syn_shelf::mark(&page);"
                               "    }"
                               "    kept.page.len()"
                               "}"))
             (other (write-text "syn_counter.rs"
                                "pub struct SynMarker {"
                                "    pub count: u8,"
                                "}"
                                "pub fn syn_count() -> u8 {"
                                "    SynMarker { count: 3 }.count"
                                "}")))
         (flet ((verdict (path)
                  (handler-case (progn (rust:load path :package :clrust-interop-test) :loaded)
                    (rust:rust-compile-error (e)
                      (let ((text (princ-to-string e)))
                        (subseq text 0 (position #\Newline text)))))))
           (cl:list (verdict lent)
                    (verdict other)
                    (values (rust:eval "syn_count()" :package :clrust-interop-test))
                    (verdict lent))))
       '("error[E0597]: `page` does not live long enough"
         :loaded
         3
         "error[E0597]: `page` does not live long enough"))

(check "... nor at the prompt, when a later line has a type of its name in a module"
       (cl:list (compile-error "struct SynSlip<'s> { text: &'s str }")
                ;; (nothing is handed over that it could have been lent by)
                (compile-error "fn syn_blank() -> SynSlip { SynSlip { text: \"\" } }")
                (compile-error "mod syn_drawer { pub struct SynSlip { pub count: u8 } }")
                ;; (that one holds nothing: the one that is meant here does, as it did)
                (compile-error "fn syn_blank() -> SynSlip { SynSlip { text: \"\" } }")
                (compile-error "fn syn_text(slip: SynSlip) -> &str { slip.text }")
                (compile-error "fn syn_count_of(slip: syn_drawer::SynSlip) -> u8 { slip.count }")
                (compile-error "fn syn_text_of(slip: syn_drawer::SynSlip) -> &str { \"\" }"))
       '(:compiled
         "error[E0106]: missing lifetime specifier"
         :compiled
         "error[E0106]: missing lifetime specifier"
         :compiled
         :compiled
         "error[E0106]: missing lifetime specifier"))

(check "... and a type parameter of a struct is no type of that name, in what its fields are"
       (cl:list (compile-error "struct SynTag<'t> { text: &'t str }")
                (compile-error "struct SynRack<SynTag> { front: SynTag, rest: Vec<SynTag> }")
                (compile-error "struct SynBin<T> { front: T, tag: SynTag }"))
       '(:compiled :compiled "error[E0106]: missing lifetime specifier"))

;;; --- what the runtime says of a type, which only the compiler can write as Rust does

(check "a trait object of a type that has no such method is named as Rust writes the type"
       (handler-case (clrust::dyn-impl 'no-such-method (clrust::make-dyn-box '(:vec (:option :i32)) #() t))
         (error (e) (princ-to-string e)))
       (format nil "~S has no implementation for the Rust type `Vec<Option<i32>>`" 'no-such-method))

;;; ------------------------------------------------------------------
;;; What goes by the value comes to what the type says (docs/adr/0022)
;;;
;;; Compiled Rust calls the `==` that a type has. Lisp has a value and no
;;; type, and calls RUST-EQUAL, which asks the value: and a struct answers
;;; with the function of its type, whether the program wrote that or a derive.

(defpackage :clrust-interop-byvalue (:use :cl))

(rust:eval "
#[derive(Debug, Clone, Copy)]
enum Lamp { Lit, Glowing, Out }

// Two lamps are the same when both give light, or neither does.
impl PartialEq for Lamp {
    fn eq(&self, other: &Lamp) -> bool { matches!(self, Lamp::Out) == matches!(other, Lamp::Out) }
}

#[derive(Debug, Clone, PartialEq)]
struct Post { lamp: Lamp, height: u8 }

#[derive(Debug, Clone, PartialEq)]
enum Mark { Bare, Lamp(Lamp), Post { post: Post }, Row(Vec<Lamp>) }

#[derive(Debug, Clone)]
struct Hail(String);

impl PartialEq for Hail {
    fn eq(&self, other: &Hail) -> bool { self.0.eq_ignore_ascii_case(&other.0) }
}

fn post(lamp: Lamp, height: u8) -> Post { Post { lamp, height } }
fn hail(text: &str) -> Hail { Hail(text.to_string()) }
" :package :clrust-interop-byvalue)

(defun byvalue (name &rest arguments)
  (apply (intern name :clrust-interop-byvalue) arguments))

(check "RUST-EQUAL of two structs is the `==` that a derive wrote for their type: field by field, as the type of each field has it"
       (cl:list (clrust.runtime:rust-equal (byvalue "POST" :lit 3) (byvalue "POST" :glowing 3))
                (clrust.runtime:rust-equal (byvalue "POST" :lit 3) (byvalue "POST" :out 3))
                (clrust.runtime:rust-equal (byvalue "POST" :lit 3) (byvalue "POST" :lit 4)))
       '(t nil nil))

(check "... and of two values of an enum, variant by variant"
       (cl:list (clrust.runtime:rust-equal (byvalue "MAKE-MARK-LAMP" :lit) (byvalue "MAKE-MARK-LAMP" :glowing))
                (clrust.runtime:rust-equal (byvalue "MAKE-MARK-LAMP" :lit) (byvalue "MAKE-MARK-LAMP" :out))
                (clrust.runtime:rust-equal (byvalue "MAKE-MARK-ROW" (vector :lit :out))
                                           (byvalue "MAKE-MARK-ROW" (vector :glowing :out)))
                (clrust.runtime:rust-equal (byvalue "MAKE-MARK-POST" :post (byvalue "POST" :lit 1))
                                           (byvalue "MAKE-MARK-POST" :post (byvalue "POST" :glowing 1)))
                (clrust.runtime:rust-equal (byvalue "MAKE-MARK-LAMP" :lit) :bare)
                (clrust.runtime:rust-equal :bare (byvalue "MAKE-MARK-LAMP" :lit))
                (clrust.runtime:rust-equal :bare :bare))
       '(t nil t t nil nil t))

(check "... wherever the library holds them"
       (cl:list (clrust.runtime:rust-equal (vector (byvalue "POST" :lit 3)) (vector (byvalue "POST" :glowing 3)))
                (clrust.runtime:rust-equal (rust:some (byvalue "HAIL" "ahoy")) (rust:some (byvalue "HAIL" "AHOY")))
                (clrust.runtime:rust-equal (rust:ok (vector (byvalue "HAIL" "ahoy") 1))
                                           (rust:ok (vector (byvalue "HAIL" "avast") 1))))
       '(t t nil))

(check "a struct is asked for the `==` of its type only of another value of that type"
       (cl:list (clrust.runtime:rust-equal (byvalue "HAIL" "ahoy") "ahoy")
                (clrust.runtime:rust-equal (byvalue "HAIL" "ahoy") (byvalue "POST" :lit 1))
                (clrust.runtime:rust-equal (byvalue "POST" :lit 1) :bare))
       '(nil nil nil))

;;; The same of an order. Compiled Rust calls the `cmp` of the type; Lisp calls
;;; RUST-COMPARE, and a struct answers with the function of its type. And a
;;; BTreeMap that Rust made was handed the order of its keys, and keeps it.

(defpackage :clrust-interop-byorder (:use :cl))

(rust:eval "
use std::cmp::Ordering;
use std::collections::BTreeMap;

// The watches of a day, numbered from the last: their order is that of the numbers.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
enum Watch { Morning = 3, Forenoon = 2, Dog = 1 }

// The same three words, in the order they are written.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
enum Meal { Morning, Forenoon, Dog }

#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord)]
struct Turn { watch: Watch, bells: u8 }

#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord)]
enum Call { All, Hands(Watch), Turn { turn: Turn } }

// The longest rope comes first.
#[derive(Debug, Clone, PartialEq, Eq)]
struct Rope(String);

impl Ord for Rope {
    fn cmp(&self, other: &Rope) -> Ordering { other.0.len().cmp(&self.0.len()) }
}

impl PartialOrd for Rope {
    fn partial_cmp(&self, other: &Rope) -> Option<Ordering> { Some(self.cmp(other)) }
}

fn turn(watch: Watch, bells: u8) -> Turn { Turn { watch, bells } }
fn rope(text: &str) -> Rope { Rope(text.to_string()) }
fn fed(meal: Meal) -> bool { meal < Meal::Dog }

fn roster() -> BTreeMap<Watch, u8> {
    let mut roster = BTreeMap::new();
    roster.insert(Watch::Morning, 4);
    roster.insert(Watch::Dog, 2);
    roster
}
" :package :clrust-interop-byorder)

(defun byorder (name &rest arguments)
  (apply (intern name :clrust-interop-byorder) arguments))

(check "RUST-COMPARE of two structs is the `cmp` that a derive wrote for their type: field by field, a field that is an enum by the numbers its variants are given"
       (cl:list (clrust.runtime:rust-compare (byorder "TURN" :morning 1) (byorder "TURN" :dog 9))
                (clrust.runtime:rust-compare (byorder "TURN" :dog 1) (byorder "TURN" :forenoon 0))
                (clrust.runtime:rust-compare (byorder "TURN" :dog 1) (byorder "TURN" :dog 4))
                (clrust.runtime:rust-compare (byorder "TURN" :dog 1) (byorder "TURN" :dog 1))
                (clrust.runtime:rust-less (byorder "TURN" :forenoon 7) (byorder "TURN" :morning 0)))
       '(1 -1 -1 0 t))

(check "... and of two values of an enum, variant by variant"
       (cl:list (clrust.runtime:rust-compare (byorder "MAKE-CALL-HANDS" :dog) (byorder "MAKE-CALL-HANDS" :morning))
                (clrust.runtime:rust-compare (byorder "MAKE-CALL-HANDS" :dog) :all)
                (clrust.runtime:rust-compare :all (byorder "MAKE-CALL-HANDS" :dog))
                (clrust.runtime:rust-compare (byorder "MAKE-CALL-TURN" :turn (byorder "TURN" :dog 1))
                                             (byorder "MAKE-CALL-HANDS" :morning))
                (clrust.runtime:rust-compare (byorder "MAKE-CALL-TURN" :turn (byorder "TURN" :morning 1))
                                             (byorder "MAKE-CALL-TURN" :turn (byorder "TURN" :forenoon 8))))
       '(-1 1 -1 1 1))

(check "... or the `cmp` that the program wrote, wherever the library holds the values"
       (cl:list (clrust.runtime:rust-compare (byorder "ROPE" "sheet") (byorder "ROPE" "halyard"))
                (clrust.runtime:rust-compare (vector (byorder "ROPE" "sheet") 1) (vector (byorder "ROPE" "brace") 2))
                (clrust.runtime:rust-compare (rust:some (byorder "ROPE" "halyard")) (rust:some (byorder "ROPE" "sheet")))
                (clrust.runtime:rust-compare (rust:some (byorder "ROPE" "halyard")) :none)
                (clrust.runtime:rust-less (byorder "ROPE" "halyard") (byorder "ROPE" "sheet")))
       '(1 -1 -1 1 t))

(check "a struct is asked for the order of its type only of another value of that type"
       (cl:list (clrust.runtime:rust-compare (byorder "ROPE" "sheet") "sheet")
                (clrust.runtime:rust-compare (byorder "ROPE" "sheet") (byorder "TURN" :dog 1)))
       '(0 0))

(check "a BTreeMap that Rust made keeps the order of its keys' type when Lisp puts a key in"
       (let ((roster (byorder "ROSTER"))
             (keys '()))
         (setf (rust:sorted-get :forenoon roster) 8)
         (rust:do-sorted (key value roster) (push (cl:list key value) keys))
         (cl:list (nreverse keys) (rust:sorted-get :dog roster) (byorder "FED" :forenoon)))
       '(((:dog 2) (:forenoon 8) (:morning 4)) 2 t))

;;; And of a clone. Compiled Rust calls the `clone` of the type; Lisp calls
;;; CLONE-VALUE, and a struct answers with the function of its type, which
;;; clones each field as the type of the field has it.

(defpackage :clrust-interop-byclone (:use :cl))

(rust:eval "
// A key that is copied is a blank until it is cut again.
#[derive(Debug, PartialEq)]
enum Key { Cut, Blank }

impl Clone for Key {
    fn clone(&self) -> Key { Key::Blank }
}

#[derive(Debug, Clone, PartialEq)]
struct Ring { first: Key, rest: Vec<Key>, label: String }

#[derive(Debug, Clone, PartialEq)]
enum Hook { Empty, One(Key), Ring { ring: Ring } }

fn ring(label: &str) -> Ring { Ring { first: Key::Cut, rest: vec![Key::Cut, Key::Cut], label: label.to_string() } }
fn keys(ring: &Ring) -> Vec<Key> { let mut all = vec![ring.first.clone()]; all.extend(ring.rest.iter().cloned()); all }
fn cut(ring: &Ring) -> usize { (ring.first == Key::Cut) as usize + ring.rest.iter().filter(|k| **k == Key::Cut).count() }
" :package :clrust-interop-byclone)

(defun byclone (name &rest arguments)
  (apply (intern name :clrust-interop-byclone) arguments))

(check "CLONE-VALUE of a struct is the `clone` that a derive wrote for its type: of each field, as the type of the field has it"
       (let* ((ring (byclone "RING" "hall"))
              (copy (clrust.runtime:clone-value ring)))
         (cl:list (byclone "CUT" ring) (byclone "CUT" copy)
                  (eq copy ring)
                  (clrust.runtime:rust-equal (byclone "RING-LABEL" copy) "hall")
                  (eq (byclone "RING-LABEL" copy) (byclone "RING-LABEL" ring))))
       '(3 0 nil t nil))

(check "... and of a value of an enum, the variant that it is"
       (cl:list (clrust.runtime:clone-value (byclone "MAKE-HOOK-ONE" :cut))
                (byclone "CUT" (byclone "HOOK-RING-RING"
                                        (clrust.runtime:clone-value
                                         (byclone "MAKE-HOOK-RING" :ring (byclone "RING" "gate")))))
                (clrust.runtime:clone-value :empty))
       (cl:list (byclone "MAKE-HOOK-ONE" :blank) 0 :empty))

(check "... wherever the library holds it"
       (cl:list (byclone "CUT" (aref (clrust.runtime:clone-value (vector (byclone "RING" "a"))) 0))
                (byclone "CUT" (rust:some-value (clrust.runtime:clone-value (rust:some (byclone "RING" "b"))))))
       '(0 0))

;;; A hash is a function of the type as well. A table that Rust made was made
;;; with the `==` and the `hash` of the type of its keys, and Lisp's GETHASH
;;; goes by them.

(defpackage :clrust-interop-byhash (:use :cl))

(rust:eval "
use std::collections::{HashMap, HashSet};
use std::hash::{Hash, Hasher};

// A peg is the same peg whatever is hung on it.
#[derive(Debug, Clone)]
struct Peg { row: u8, hung: String }

impl PartialEq for Peg {
    fn eq(&self, other: &Peg) -> bool { self.row == other.row }
}
impl Eq for Peg {}
impl Hash for Peg {
    fn hash<H: Hasher>(&self, state: &mut H) { state.write_u8(self.row); }
}

// Two of these are one: and neither holds anything that could say so.
#[derive(Debug, Clone, Copy)]
enum Wall { North, Draughty, South }

impl PartialEq for Wall {
    fn eq(&self, other: &Wall) -> bool { matches!(self, Wall::South) == matches!(other, Wall::South) }
}
impl Eq for Wall {}
impl Hash for Wall {
    fn hash<H: Hasher>(&self, state: &mut H) { state.write_u8(matches!(self, Wall::South) as u8); }
}

#[derive(Debug, Clone, PartialEq, Eq, Hash)]
struct Rack { peg: Peg, wall: Wall, size: u16 }

fn peg(row: u8, hung: &str) -> Peg { Peg { row, hung: hung.to_string() } }
fn rack(row: u8, hung: &str, wall: Wall) -> Rack { Rack { peg: peg(row, hung), wall, size: 4 } }
fn hall() -> HashMap<Peg, u32> { HashMap::from([(peg(1, \"coat\"), 10), (peg(2, \"hat\"), 20)]) }
fn walls() -> HashSet<Wall> { HashSet::from([Wall::North]) }
fn racks() -> HashSet<Rack> { HashSet::from([rack(3, \"scarf\", Wall::North)]) }
fn has(hall: &HashMap<Peg, u32>, peg: &Peg) -> Option<u32> { hall.get(peg).copied() }
fn bare() -> HashMap<Wall, u8> { HashMap::new() }
" :package :clrust-interop-byhash)

(defun byhash (name &rest arguments)
  (apply (intern name :clrust-interop-byhash) arguments))

(check "GETHASH finds a key in a HashMap that Rust made by the `==` and the `hash` of the keys' type"
       (let ((hall (byhash "HALL")))
         (cl:list (gethash (byhash "PEG" 1 "nothing") hall)
                  (gethash (byhash "PEG" 3 "coat") hall)
                  (progn (setf (gethash (byhash "PEG" 2 "cap") hall) 21)
                         (hash-table-count hall))
                  (rust:some-value (byhash "HAS" hall (byhash "PEG" 2 "hat")))))
       '(10 nil 2 21))

(check "... where the keys are bare variants, which cannot say it themselves"
       (let ((walls (byhash "WALLS"))
             (bare (byhash "BARE")))
         (setf (gethash :draughty bare) 1
               (gethash :north bare) 2
               (gethash :south bare) 3)
         (cl:list (gethash :draughty walls) (gethash :south walls)
                  (hash-table-count bare) (gethash :draughty bare)))
       '(:north nil 2 2))

(check "... and where their type's two are what derives wrote, over types that have their own"
       (let ((racks (byhash "RACKS")))
         (cl:list (and (gethash (byhash "RACK" 3 "glove" :draughty) racks) t)
                  (gethash (byhash "RACK" 3 "scarf" :south) racks)
                  (gethash (byhash "RACK" 4 "scarf" :north) racks)))
       '(t nil nil))

(check "a copy of such a table that goes by the value finds its keys as the table did"
       (let* ((hall (byhash "HALL"))
              (copy (clrust.runtime:clone-value hall))
              (walls (clrust.runtime:clone-value (byhash "WALLS"))))
         (cl:list (eq copy hall) (gethash (byhash "PEG" 1 "nothing") copy)
                  (clrust.runtime:rust-equal copy hall)
                  (gethash :draughty walls)
                  (clrust.runtime:rust-equal walls (byhash "WALLS"))))
       '(nil 10 t :north t))

(check "a table that Lisp made finds a struct by the `==` and the `hash` that its type has"
       (let ((mine (rust:make-hash-map)))
         (setf (gethash (byhash "PEG" 5 "umbrella") mine) 50)
         (cl:list (gethash (byhash "PEG" 5 "cane") mine)
                  (rust:some-value (byhash "HAS" mine (byhash "PEG" 5 "stick")))
                  (gethash (byhash "PEG" 6 "umbrella") mine)))
       '(50 50 nil))

;;; ------------------------------------------------------------------
;;; Packages of cargo's (docs/adr/0029)

(defun beside (name &optional (base *load-truename*))
  "The directory NAME, beside this file or in the directory BASE."
  (merge-pathnames name (make-pathname :name nil :type nil :defaults base)))
(defvar *tonnage* (beside "crates/tonnage/"))

(check "a package of cargo's is loaded with what it needs, each crate in a package of its own"
       (let ((hull (rust:load-crate (beside "hull/" *tonnage*) :package "SLIPWAY")))
         (cl:list (package-name hull)
                  (and (find-package "RUST.PLANK") (find-package "RUST.PLANK.TIMBER") t)
                  (nth-value 1 (find-symbol "BUILD" hull))
                  (nth-value 1 (find-symbol "LIGHTEST" hull))))
       '("RUST.HULL" t :external nil))

(defun of-crate (package name &rest args)
  "Call the function that Rust's NAME is in PACKAGE."
  (apply (find-symbol name package) args))

(check "Lisp calls what is `pub` there"
       (let ((planks (rust:ok-value (of-crate "RUST.PLANK" "PLANK.SAWN" :oak 7))))
         (cl:list (of-crate "RUST.PLANK" "PLANK.LENGTH" planks)
                  (funcall (rust:eval "|p: &plank::Plank| format!(\"{p:?}\")" :package "RUST.HULL") planks)))
       '(7 "Plank { of: Oak, length: 7 }"))

(defpackage :slipway (:use :cl))

(check "the crate's name is one that the Rust of that package may use from then on"
       (cl:list (rust:eval "hull::build(&[(hull::Wood::Pine, 3)]).unwrap().len()" :package "SLIPWAY")
                (rust:eval "use hull::log; hull::Mast::default().height" :package "SLIPWAY"))
       '(1 0.0))

(check "... and no name of what it needs itself"
       (handler-case (rust:eval "plank::LONGEST" :package "SLIPWAY")
         (error (e) (and (search "E0433" (princ-to-string e)) t))))

(check "... nor of another package's"
       (handler-case (rust:eval "hull::Mast::default()" :package :clrust-interop-test)
         (error (e) (and (search "E0433" (princ-to-string e)) t))))

(check "it may be loaded again"
       (progn (rust:load-crate (beside "hull/" *tonnage*) :package "SLIPWAY")
              (rust:eval "hull::build(&[(hull::Wood::Pine, 3), (hull::Wood::Oak, 13)]).is_err()"
                         :package "SLIPWAY")))

(check "with the features that are asked for"
       (let ((yard (beside "crates/shipyard/yard/")))
         (flet ((bolts (&rest options)
                  (apply #'rust:load-crate yard :package "SLIPWAY" options)
                  (rust:eval "yard::riveted(1).len()" :package "SLIPWAY")))
           (cl:list (bolts) (bolts :default-features nil) (bolts :features '("hoist")))))
       '(2 1 2))

(check "a dependency's path may be one from the root, whatever directory names it"
       (mapcar (lambda (path) (sb-ext:native-namestring (clrust::file-in "/yard/hull/" path)))
               '("../mast/" "/loft/sail/"))
       '("/yard/hull/../mast/" "/loft/sail/"))

;;; Build scripts (docs/adr/0035), from Lisp. What they write goes to a
;;; directory of its own here, and not under the package's.

(defpackage :drydock (:use :cl))

(defun with-target (thunk)
  (let ((was (sb-posix:getenv "CARGO_TARGET_DIR")))
    (sb-posix:setenv "CARGO_TARGET_DIR" (sb-ext:native-namestring (scratch "target/")) 1)
    (unwind-protect (funcall thunk)
      (if was (sb-posix:setenv "CARGO_TARGET_DIR" was 1) (sb-posix:unsetenv "CARGO_TARGET_DIR")))))

(defun turned-away (name)
  "What is said of the package NAME, of tests/crates/turned-away."
  (with-target (lambda ()
                 (handler-case (rust:load-crate (beside (format nil "crates/turned-away/~A/" name)))
                   (error (e) (princ-to-string e))))))

(check "a crate with a build script is loaded as any other, and is as the script has it"
       (let ((*error-output* (make-broadcast-stream)))
         (with-target (lambda ()
                        (rust:load-crate (beside "crates/drydock/") :package "DRYDOCK")
                        (cl:list (rust:eval "drydock::keelson() + drydock::DEPTHS.len() as u32" :package "DRYDOCK")
                                 (rust:eval "drydock::found::said().join(\" \")" :package "DRYDOCK")
                                 (sb-posix:getenv "OUT_DIR")))))
       '(7 "modern cells three berths a feature" nil))

;;; What is kept of the crates that a package needs (docs/adr/0036), in a Lisp
;;; that goes on: the script of `rope` writes a line for each time that it is run.

(defun run-mooring (&rest options)
  "What the program of tests/crates/mooring prints second, and how often the
crates that it needs have been compiled."
  (let ((log (scratch "ropes.log")))
    (sb-posix:setenv "ROPE_LOG" (sb-ext:native-namestring log) 1)
    (unwind-protect
         (let ((said (with-output-to-string (*standard-output*)
                       (with-target (lambda ()
                                      (apply #'rust:run (beside "crates/mooring/") :package "MOORED" options))))))
           (cl:list (with-input-from-string (in said) (read-line in) (read-line in))
                    (with-open-file (in log) (loop while (read-line in nil) count t))))
      (sb-posix:unsetenv "ROPE_LOG"))))

(check "the crates that a package needs are compiled once in a session"
       (cl:list (run-mooring) (run-mooring))
       '(("50 of 10" 1) ("50 of 10" 1)))

(check "and again when they are to be others"
       (cl:list (run-mooring :features '("wide")) (run-mooring :features '("wide")) (run-mooring))
       '(("100 of 20" 2) ("100 of 20" 2) ("50 of 10" 3)))

(check "or when what one of them asked of the environment is another"
       (progn (sb-posix:setenv "ROPE_MADE_FOR" "7" 1)
              (unwind-protect (run-mooring) (sb-posix:unsetenv "ROPE_MADE_FOR")))
       '("35 of 7" 4))

(check "or when another crate was compiled in the place of one of them"
       (let ((rope (scratch "rope/")))
         (cl:list (run-mooring)
                  (progn
                    (ensure-directories-exist (merge-pathnames "src/" rope))
                    (with-open-file (out (merge-pathnames "Cargo.toml" rope) :direction :output)
                      (format out "[package]~%name = \"rope\"~%version = \"3.0.0\"~%"))
                    (with-open-file (out (merge-pathnames "src/lib.rs" rope) :direction :output)
                      (format out "pub const MADE_FOR: u8 = 3;~%"))
                    (rust:load-crate rope :package "MOORED")
                    (rust:eval "rope::MADE_FOR" :package "MOORED"))
                  (run-mooring)))
       '(("50 of 10" 5) 3 ("50 of 10" 6)))

(check "one that is linked with a library is refused, and says which"
       (turned-away "scripted")
       "`scripted` is linked with the library `hoist`, which is not of Rust: clrust links nothing")

(check "what its script says when it fails is told, and how it left"
       (let ((said (turned-away "melts")))
         (mapcar (lambda (words) (and (search words said) t))
                 '("failed to run custom build command for `melts v0.2.1`" "exit status: 3" "no coal")))
       '(t t t))

(check "a program is built from Lisp too, by a Lisp of its own"
       (let ((file (scratch "slip.rs")) (made (scratch "slip")))
         (with-open-file (out file :direction :output)
           (write-string "fn main() { println!(\"{}\", (1..=9).product::<u32>()); }" out))
         (let ((*standard-output* (make-broadcast-stream)) (*error-output* (make-broadcast-stream)))
           (rust:build file made))
         (with-output-to-string (said)
           (sb-ext:run-program (sb-ext:native-namestring made) '() :output said)))
       (format nil "362880~%"))

;;; Procedural macros (docs/adr/0034), from Lisp

(defpackage :smithy (:use :cl))
(rust:load-crate (beside "crates/foundry/ladle/") :package "SMITHY")
(rust:load-crate (beside "crates/foundry/mould/") :package "SMITHY")

(check "a derive of a crate that was loaded is one that Rust may use from then on"
       (cl:list (rust:eval "#[derive(ladle::Pour)] struct Ingot { #[pour(name = \"mass\")] kg: u32, metal: String }
                            ladle::Pour::pour(&Ingot { kg: 3, metal: \"tin\".to_string() })"
                           :package "SMITHY")
                (rust:eval "<Ingot as ladle::Pour>::KIND" :package "SMITHY"))
       '("Ingot(mass=3kg, metal=<tin>)" "Ingot"))

(check "and so is a macro that is called"
       (rust:eval "mould::total!(1, 2, 39)" :package "SMITHY")
       42)

(check "what it writes is checked as what anybody writes is, and said where it was asked for"
       (handler-case (rust:eval "#[derive(ladle::Pour)] struct Bare(f32);" :package "SMITHY")
         (error (e) (let ((text (princ-to-string e)))
                      (cl:list (and (search "E0277" text) t) (and (search "1:10" text) t)))))
       '(t t))

;;; ------------------------------------------------------------------
;;; Trait objects whose traits are given types (docs/adr/0032), and what is
;;; implemented for an object's type (docs/adr/0033), from Lisp

(defpackage :listeners (:use :cl)
  (:import-from :clrust-interop-test #:check #:*checks* #:*failures*))
(in-package :listeners)

(rust:eval "
pub enum Signal { Key(char), Quit }
pub trait Listener<E> { fn hear(&mut self, event: &E) -> bool; fn name(&self) -> String { \"some listener\".to_string() } }
pub struct Typed { pub text: String }
impl Listener<Signal> for Typed {
    fn hear(&mut self, event: &Signal) -> bool {
        match event { Signal::Key(c) => { self.text.push(*c); true } Signal::Quit => false }
    }
}
impl Listener<u8> for Typed { fn hear(&mut self, event: &u8) -> bool { *event > 9 } }
pub fn typed() -> Box<dyn Listener<Signal>> { Box::new(Typed { text: String::new() }) }
pub fn typed_too() -> Box<dyn Listener<u8>> { Box::new(Typed { text: String::new() }) }
pub fn quit() -> Signal { Signal::Quit }
pub fn key(c: char) -> Signal { Signal::Key(c) }
pub fn tell(all: &mut Vec<Box<dyn Listener<Signal>>>, event: Signal) -> usize {
    all.iter_mut().filter_map(|one| if one.hear(&event) { Some(()) } else { None }).count()
}
pub fn heard(one: &mut dyn Listener<Signal>, event: &Signal) -> (bool, String) { (one.hear(event), one.name()) }
pub fn heard_byte(one: &mut dyn Listener<u8>, event: u8) -> bool { one.hear(&event) }
impl dyn Listener<Signal> { pub fn twice(&mut self, event: &Signal) -> bool { self.hear(event) && self.hear(event) } }
impl std::fmt::Display for dyn Listener<Signal> {
    fn fmt(&self, f: &mut std::fmt::Formatter) -> std::fmt::Result { write!(f, \"[{}]\", self.name()) }
}
pub fn show(one: &dyn Listener<Signal>) -> String { format!(\"{one}\") }
pub fn twice(one: &mut dyn Listener<Signal>, event: &Signal) -> bool { one.twice(event) }
pub trait Source { type Item; fn pull(&mut self) -> Option<Self::Item>; }
pub fn pulled(from: &mut dyn Source<Item = i32>) -> i32 { let mut sum = 0; while let Some(n) = from.pull() { sum += n } sum }
pub trait Step { fn step(&self, n: i32) -> i32; }
pub fn riser() -> impl Step { struct Up; impl Step for Up { fn step(&self, n: i32) -> i32 { n + 1 } } Up }
pub fn stepped(n: i32) -> i32 { riser().step(n) }
" :package :listeners)

(check "a trait with a type parameter is a generic function for each type that an object names"
       (list (typep #'listener<signal>.hear 'generic-function)
             (typep #'listener<u8>.hear 'generic-function)
             (documentation 'listener<signal>.hear 'function))
       '(t t "fn Listener<Signal>::hear(&mut self, event: &Signal) -> bool"))
(check "a Rust value is told of either by its class"
       (let ((typed (typed)))
         (list (listener<signal>.hear typed (key #\a)) (listener<u8>.hear typed 4) (typed-text typed)))
       '(t nil "a"))

(defclass counting () ((heard :initform 0 :accessor heard-so-far)))
(defmethod listener<signal>.hear ((self counting) event) (declare (ignore event)) (incf (heard-so-far self)) t)
(check "a Lisp class is a `dyn Listener<Signal>` by a method on that function, with what the trait provides"
       (let ((mine (make-instance 'counting)))
         (list (multiple-value-list (heard mine (key #\b))) (twice mine (quit)) (heard-so-far mine) (show mine)))
       '((#(t "some listener")) t 3 "[some listener]"))
(check "... and is in a Vec of them with a Rust value"
       (let ((mine (make-instance 'counting)) (all (make-array 0 :adjustable t :fill-pointer t)))
         (vector-push-extend mine all) (vector-push-extend (typed) all)
         (list (tell all (key #\c)) (tell all (quit)) (heard-so-far mine)))
       '(2 1 2))
(check "... but no `dyn Listener<u8>`, which CLOS says"
       (handler-case (heard-byte (make-instance 'counting) 1) (error () :refused))
       :refused)
(defclass some-numbers () ((left :initarg :left :accessor numbers-left)))
(defmethod source.pull ((self some-numbers))
  (if (numbers-left self) (rust:some (pop (numbers-left self))) :none))
(check "a trait that has an associated type only keeps its one function"
       (pulled (make-instance 'some-numbers :left (list 1 2 3)))
       6)
(check "what is implemented for an object's type is a function"
       (list (functionp #'dyn<listener<signal>>.twice)
             (let ((mine (make-instance 'counting))) (dyn<listener<signal>>.twice mine (quit))))
       '(t t))

(check "an impl for a `dyn` that is `Send` too, and one for that which is not, are for one type"
       (handler-case
           (rust:eval "trait Bell { fn ring(&self) -> u8; }
impl dyn Bell { fn twice(&self) -> u8 { self.ring() } }
impl dyn Bell + Send { fn twice(&self) -> u8 { self.ring() + 1 } }" :package :listeners)
         (error (e) (let ((text (princ-to-string e))) (subseq text 0 (position #\Newline text)))))
       "error: `dyn Bell` and `dyn Bell + Send` are one type here, and there is a function of one name for each: they have to be the same")
(check "a function gives back another type behind the same `impl`, compiled again, and its callers go on"
       (list (stepped 5)
             (progn (rust:eval "pub fn riser() -> impl Step { struct Up(i32); impl Step for Up { fn step(&self, n: i32) -> i32 { n + self.0 } } Up(100) }"
                               :package :listeners)
                    (stepped 5)))
       '(6 105))
(check "a trait that is written again at the prompt has its objects made again"
       (progn (rust:eval "
pub trait Source { type Item; fn pull(&mut self) -> Option<Self::Item>; fn left(&self) -> usize { 7 } }
pub struct Down(i32);
impl Source for Down { type Item = i32; fn pull(&mut self) -> Option<i32> { self.0 -= 1; if self.0 < 0 { None } else { Some(self.0) } } }
pub fn left() -> (usize, i32) { let mut it: Box<dyn Source<Item = i32>> = Box::new(Down(4)); let left = it.left(); let mut sum = 0; while let Some(n) = it.pull() { sum += n } (left, sum) }"
                         :package :listeners)
              (funcall 'left))
       #(7 6))

(in-package :clrust-interop-test)

;;; ------------------------------------------------------------------
;;; Raw pointers. What Rust leaves undefined is a panic here, at the place
;;; where it is done, and says which it is: rustc has nothing to compare.

(defpackage :pointing (:use :cl))
(rust:eval "
pub fn at_null() -> i32 { let p: *const i32 = std::ptr::null(); unsafe { *p } }
pub fn write_null() { let p: *mut i32 = std::ptr::null_mut(); unsafe { *p = 1 } }
pub fn at_number() -> u8 { let p = 4096 as *const u8; unsafe { *p } }
pub fn past_end(n: usize) -> i32 { let v = [1, 2, 3]; let p = v.as_ptr(); unsafe { *p.add(n) } }
pub fn before() -> i32 { let v = [1, 2, 3]; unsafe { *v.as_ptr().sub(1) } }
pub fn from_no_row() -> i32 { let n = 5; let p = &n as *const i32; unsafe { *p.add(1) } }
pub fn slice_too_long() -> usize { let v = [1u8, 2]; unsafe { std::slice::from_raw_parts(v.as_ptr(), 3).len() } }
pub fn two_rows() -> isize { let (a, b) = ([1, 2], [1, 2]); unsafe { a.as_ptr().offset_from(b.as_ptr()) } }
pub struct Cat { pub lives: u8 }
pub struct Dog { pub name: String }
pub fn wrong_type() -> usize { let c = Cat { lives: 9 }; let p = &c as *const Cat as *const Dog; unsafe { (*p).name.len() } }
pub fn through_shared() { let n = 1; let r = &n; let p = r as *const i32 as *mut i32; unsafe { *p = 2 } }
pub fn same_place(a: &i32, b: &i32) -> bool { std::ptr::eq(a, b) }
pub fn seen_and_changed() { let mut n = 7u32; let p = &mut n as *mut u32 as *mut [u8; 4]; unsafe { (*p)[0] = 1 } }
pub fn never_given() -> String { let s = std::mem::MaybeUninit::<String>::uninit(); unsafe { s.assume_init() } }
pub fn no_variant() -> u8 { #[repr(u8)] #[derive(Clone, Copy)] enum E { A = 1, B = 2 } let e: E = unsafe { std::mem::transmute(3u8) }; e as u8 }
pub fn no_bool() -> bool { unsafe { std::mem::transmute(2u8) } }
pub fn no_rc() -> i32 { let n = 5; let r = unsafe { std::rc::Rc::from_raw(&n as *const i32) }; *r }
pub fn too_much_room() -> usize { let mut v = std::mem::ManuallyDrop::new(vec![1, 2]); let v = unsafe { Vec::from_raw_parts(v.as_mut_ptr(), 2, 4000) }; v.len() }
pub fn not_a_zero() -> String { unsafe { std::mem::zeroed() } }
" :package :pointing)

(check "a null pointer is not looked behind, nor written through"
       (cl:list (panic-message (pointing::at-null)) (panic-message (pointing::write-null)))
       '("null pointer dereference: a null pointer cannot be read"
         "null pointer dereference: a null pointer cannot be written"))
(check "nor is one that was made of a number"
       (panic-message (pointing::at-number))
       "a pointer that was made of the number 4096 is to nothing: it cannot be read")
(check "a pointer into a row stays in the row"
       (cl:list (pointing::past-end 2) (panic-message (pointing::past-end 3)) (panic-message (pointing::before))
             (panic-message (pointing::slice-too-long)))
       '(3 "pointer out of bounds: it is to place 3 of a row that has 3, and cannot be read"
         "pointer out of bounds: it is to place -1 of a row that has 3, and cannot be read"
         "a slice of 3 items was made from place 0 of a row that has 2"))
(check "nothing is beside what is in no row, and two rows are no distance apart"
       (cl:list (panic-message (pointing::from-no-row)) (panic-message (pointing::two-rows)))
       '("a pointer was stepped that is to no row: it is to one value, and nothing is beside it"
         "the distance was asked between two pointers that are not to one row"))
(check "what a pointer was cast to has to be there when it is looked behind"
       (panic-message (pointing::wrong-type))
       "the pointer says that a `Dog` is there, and something else is")
(check "a pointer that was made from a `&` to a number is not written through"
       (panic-message (pointing::through-shared))
       "a pointer that was made from a `&` cannot be written through")
(check "and where such a number is, nobody can tell; but two that differ are in two places"
       (cl:list (pointing::same-place 1 2) (subseq (panic-message (pointing::same-place 1 1)) 0 32))
       '(nil "clrust cannot tell where a value"))
(rust:eval "
pub fn start_of(whole: &str, from: usize) -> usize { let base = whole.as_ptr() as usize; whole[from..].as_ptr() as usize - base }
pub fn begins(whole: &str, n: usize) -> bool { whole[..n].as_ptr() == whole.as_ptr() }
pub fn elsewhere(whole: &str, from: usize) -> bool { whole[from..].as_ptr() == whole.as_ptr() }
pub fn later(whole: &str, from: usize) -> bool { whole[from..].as_ptr() > whole.as_ptr() }
pub fn within(whole: &str, from: usize) -> bool { whole.as_bytes().as_ptr_range().contains(&whole[from..].as_ptr()) }
pub fn handed_on() -> bool { let s = String::from(\"ebb\"); let p = s.as_ptr(); p == s.into_bytes().as_ptr() }
pub fn two_texts() -> (bool, bool, bool) { let (s, t) = (String::from(\"ebb\"), String::from(\"ebb\")); (s.as_ptr() == s.as_ptr(), s.as_ptr() == t.as_ptr(), s.as_ptr() as usize == t.as_ptr() as usize) }
pub fn shown(s: &str) -> bool { format!(\"{:p}\", s.as_ptr()).starts_with(\"0x\") }
pub fn lined_up(s: &str) -> bool { s[1..].as_ptr().align_offset(1) == 0 }
" :package :pointing)
(check "where a part of a text is cannot be told, however it is asked"
       (let ((whole (rust:eval "String::from(\"north by east\")")))
         (mapcar (lambda (said) (if (stringp said) (subseq said 0 (min 41 (length said))) said))
                 (cl:list (panic-message (pointing::start-of whole 6))
                          (panic-message (pointing::start-of "north by east" 6))
                          (panic-message (pointing::begins whole 5))
                          (panic-message (pointing::later whole 6))
                          (panic-message (pointing::within whole 6))
                          (panic-message (pointing::handed-on)))))
       (make-list 6 :initial-element "clrust cannot tell where a text's bytes a"))
(check "but two that begin otherwise are in two places, and so are two Strings"
       (cl:list (pointing::elsewhere "north by east" 6) (pointing::two-texts)
                (pointing::shown "ebb") (pointing::lined-up "ebb"))
       '(nil #(t nil nil) t t))
(check "what is only seen as another type is not changed as one"
       (panic-message (pointing::seen-and-changed))
       "what a pointer is to is seen as another type here, and cannot be changed through it")
(check "a value is not taken for there before it is"
       (panic-message (pointing::never-given))
       "a `String` was taken for there that is not: its `MaybeUninit` was never given one")
(check "bytes that are no value of a type do not make one"
       (cl:list (panic-message (pointing::no-variant)) (panic-message (pointing::no-bool))
             (panic-message (pointing::not-a-zero)))
       '("an enum was made of the number 3, which none of its variants is"
         "a `bool` was made of a byte that is 2"
         "`mem::zeroed` was asked for a `String`: no value of that type is all nought, or none that clrust knows of"))
(check "an Rc is made again only of what one was made into, and a Vec only of the room there is"
       (cl:list (panic-message (pointing::no-rc)) (panic-message (pointing::too-much-room)))
       '("`from_raw` was given a pointer that no `into_raw` made"
         "a Vec of 2 items, with room for 4000, was made from place 0 of a row that has 4"))

;;; ------------------------------------------------------------------
;;; Generic Rust, called from Lisp by its plain name (docs/adr/0040)

(defpackage :late-binding (:use :cl)
  (:import-from :clrust-interop-test #:check #:*checks* #:*failures* #:panic-message))
(in-package :late-binding)

(defmacro refused (form)
  "The first line of what the compiler says of the call FORM."
  `(handler-case (progn ,form :called)
     (rust:rust-compile-error (e)
       (let ((text (princ-to-string e))) (subseq text 0 (position #\Newline text))))))

(rust:rust "
use std::fmt::{self, Debug, Display};

pub trait ToBytes { fn to_bytes(&self) -> Vec<u8>; }
impl ToBytes for &str { fn to_bytes(&self) -> Vec<u8> { self.as_bytes().to_vec() } }
impl ToBytes for i64 { fn to_bytes(&self) -> Vec<u8> { self.to_be_bytes().to_vec() } }

#[derive(Debug, Clone, PartialEq)]
pub struct Bale<K, V> { pub mark: K, pub goods: V }
impl<K, V> Bale<K, V> {
    pub fn new(mark: K, goods: V) -> Bale<K, V> { Bale { mark, goods } }
    pub fn remark(&mut self, mark: K) { self.mark = mark; }
    pub fn paired<W>(self, with: W) -> (Bale<K, V>, W) { (self, with) }
}
impl<K: Debug, V: Debug> Bale<K, V> { pub fn label(&self) -> String { format!(\"[{:?}: {:?}]\", self.mark, self.goods) } }
impl Bale<i32, i32> { fn sum(&self) -> i32 { self.mark + self.goods } }
impl Bale<f64, f64> { fn sum(&self) -> f64 { self.mark + self.goods } }

#[derive(Debug, PartialEq)]
pub enum Refusal { Full, TooHeavy(usize) }
impl Display for Refusal {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        match self { Refusal::Full => write!(f, \"the hold is full\"), Refusal::TooHeavy(n) => write!(f, \"{n} bytes are too many\") }
    }
}

#[derive(Default)]
pub struct Hold { held: Vec<Vec<u8>> }
impl Hold {
    pub fn load<K: ToBytes, V: ToBytes>(&mut self, bale: &Bale<K, V>) -> Result<usize, Refusal> {
        let mut bytes = bale.mark.to_bytes();
        bytes.extend(bale.goods.to_bytes());
        if self.held.len() == 2 { return Err(Refusal::Full); }
        if bytes.len() > 12 { return Err(Refusal::TooHeavy(bytes.len())); }
        self.held.push(bytes);
        Ok(self.held.len())
    }
}
fn hold() -> Hold { Hold::default() }

fn tally<T: PartialEq>(items: &[T], wanted: &T) -> usize { items.iter().filter(|i| *i == wanted).count() }
fn named<T>(_: &T) -> &'static str { std::any::type_name::<T>() }
fn parsed<T: std::str::FromStr>(text: &str) -> Option<T> { text.parse().ok() }
fn total<I: IntoIterator<Item = T>, T: std::iter::Sum<T>>(of: I) -> T { of.into_iter().sum() }
fn first_or<T: Clone>(of: &Option<T>, otherwise: T) -> T { of.clone().unwrap_or(otherwise) }
fn swell<T: std::ops::AddAssign>(of: &mut T, by: T) { *of += by; }
fn width<const N: usize>(_: [u8; N]) -> usize { N }
fn applied<T, U>(x: T, f: impl Fn(T) -> U) -> U { f(x) }
fn already() -> usize { tally(&[1, 2, 1], &1) }

use std::collections::{BTreeMap, BTreeSet, HashMap, HashSet};
fn shown<T: Debug>(x: &T) -> String { format!(\"{x:?}\") }
fn crates_of(mark: &str) -> HashMap<String, i32> { HashMap::from([(mark.to_string(), 3)]) }
fn marks_of(n: i32) -> HashSet<i32> { HashSet::from([n]) }
fn sorted_of(n: i32) -> (BTreeMap<i32, f64>, BTreeSet<char>) { (BTreeMap::from([(n, 0.5)]), BTreeSet::from(['a', 'b'])) }
fn holds<T: std::hash::Hash + Eq>(all: &HashSet<T>, one: &T) -> bool { all.contains(one) }
fn found<K: std::hash::Hash + Eq, V: Clone>(all: &HashMap<K, V>, one: &K) -> Option<V> { all.get(one).cloned() }
fn sized<K, V, S: std::hash::BuildHasher>(all: &HashMap<K, V, S>) -> usize { all.len() }
fn either<T, S>(all: &HashSet<T, S>) -> usize { all.len() }
fn least<K: Clone + Ord, V: Clone>(all: &BTreeMap<K, V>, marks: &BTreeSet<K>) -> Option<(K, V, usize)> {
    all.iter().next().map(|(k, v)| (k.clone(), v.clone(), marks.len()))
}
fn listed<T: Debug>(all: impl IntoIterator<Item = T>) -> Vec<String> { all.into_iter().map(|x| format!(\"{x:?}\")).collect() }
")

(check "a generic function has a Lisp function under its plain name, for whatever types it is called with"
       (list (tally #(1 2 1) 1) (tally #("a" "b") "b") (tally #(1.5d0) 1.5d0) (tally #(#\a) #\b) (tally #(t nil t) t))
       '(2 1 1 0 2))
(check "that is the function which Rust would have made and used, by the name that it has"
       (list (fboundp 'tally<bool>) (tally<bool> #(t) nil)
             (documentation 'tally<char> 'function))
       (list #'tally<bool> 0 "fn tally::<char>(items: &[char], wanted: &char) -> usize"))
(check "one that is there is not made again"
       (let ((was #'tally<i32>)) (list (tally #(4) 4) (eq was #'tally<i32>)))
       '(1 t))
(check "its docstring is its signature, as it is written"
       (documentation 'tally 'function) "fn tally<T: PartialEq>(items: &[T], wanted: &T) -> usize")
(check "a value is taken for the type that it plainly is"
       (mapcar #'named (list "ebb" 7 1.5d0 1.5f0 #\a t nil (bale.new 1 2)
                             (make-array 2 :element-type '(unsigned-byte 8))
                             (make-array 2 :element-type '(signed-byte 64))
                             (make-array 2 :element-type 'single-float)
                             #("a") #(#(1.5d0)) (rust:some 4)))
       '("&str" "i32" "f64" "f32" "char" "bool" "bool" "main::Bale<i32, i32>"
         "alloc::vec::Vec<u8>" "alloc::vec::Vec<i64>" "alloc::vec::Vec<f32>"
         "alloc::vec::Vec<&str>" "alloc::vec::Vec<alloc::vec::Vec<f64>>" "core::option::Option<i32>"))
(check "a method, and a function of a type, of whatever types the value has"
       (let ((bale (bale.new "tea" 1.5d0)))
         (list (type-of bale) (bale.label bale) (bale.label (bale.new #\a bale))))
       '(bale<&str*f64> "[\"tea\": 1.5]" "['a': Bale { mark: \"tea\", goods: 1.5 }]"))
(check "what the value says goes before what a number or a text is taken for"
       (let ((bale (rust:eval "Bale::<i64, String>::new(1, String::new())" :package :late-binding)))
         (bale.remark bale 5000000000)
         (list (bale.label bale) (bale.label (aref (bale.paired bale 7) 0))
               (documentation 'bale<i64*string>.paired<i32> 'function)))
       '("[5000000000: \"\"]" "[5000000000: \"\"]"
         "fn Bale<i64, String>::paired::<i32>(self, with: i32) -> (Bale<i64, String>, i32)"))
(check "a method that each of several types made of a generic one has for itself"
       (list (bale.sum (bale.new 1 2)) (bale.sum (bale.new 1.5d0 2d0)))
       '(3 3.5d0))
(check "what a bound says of the types is known from it"
       (list (total #(1 2 3)) (total #(1.5d0 2d0))) '(6 3.5d0))
(check "the types are read out of what holds them"
       (list (first-or (rust:some "ebb") "flow") (first-or :none 3) (width #(1 2 3))
             (let ((x 4)) (swell (rust:locative x) 3) x))
       '("ebb" 3 3 7))
(check "a hash table is a HashMap or a HashSet of what is in it, whoever made it"
       (let ((mine (rust:make-hash-map)) (marks (rust:make-hash-set)))
         (setf (gethash "salt" mine) 7 (gethash 1.5d0 marks) t)
         (list (named (crates-of "tea")) (named (marks-of 4)) (shown (crates-of "tea")) (shown (marks-of 4))
               (shown mine) (named marks)))
       '("std::collections::hash::map::HashMap<&str, i32>" "std::collections::hash::set::HashSet<i32>"
         "{\"tea\": 3}" "{4}" "{\"salt\": 7}" "std::collections::hash::set::HashSet<f64>"))
(check "... and an ordered one a BTreeMap or a BTreeSet"
       (let ((both (sorted-of 2)))
         (list (named (aref both 0)) (named (aref both 1)) (shown (aref both 0)) (shown (aref both 1))))
       '("alloc::collections::btree::map::BTreeMap<i32, f64>" "alloc::collections::btree::set::BTreeSet<char>"
         "{2: 0.5}" "{'a', 'b'}"))
(check "the types are read out of a map and a set"
       (let ((both (sorted-of 2)) (numbers (rust:make-btree-set)))
         (rust:eval "fn put(all: &mut BTreeSet<i32>) { all.insert(9); }" :package :late-binding)
         (funcall 'put numbers)
         (list (holds (marks-of 4) 4) (holds (marks-of 4) 5)
               (found (crates-of "tea") "tea") (found (crates-of "tea") "salt")
               (coerce (rust:some-value (least (aref both 0) numbers)) 'list)
               (sized (crates-of "tea")) (either (marks-of 4))))
       (list t nil (rust:some 3) :none '(2 0.5d0 1) 1 1))
(check "what goes through a map is given its keys with their values, and through a set its elements"
       (list (listed (crates-of "tea")) (listed (marks-of 4)) (listed (aref (sorted-of 2) 0)) (listed (aref (sorted-of 2) 1)))
       (list #("(\"tea\", 3)") #("4") #("(2, 0.5)") #("'a'" "'b'")))
(check "a bound is asked at the call, as rustc asks it"
       (refused (hold.load (hold) (bale.new "tea" 7)))
       "error[E0277]: the trait bound `i32: ToBytes` is not satisfied")
(check "... and nothing is left of a call that was refused"
       (list (fboundp 'hold.load<&str*i32>) (refused (hold.load (hold) (bale.new "tea" 7)))
             (hold.load (hold) (bale.new "tea" "x")))
       (list nil "error[E0277]: the trait bound `i32: ToBytes` is not satisfied" (rust:ok 1)))
(check "a type that no value says is asked for"
       (list (refused (parsed "12")) (tally #() 1) (refused (applied 1 #'1+)))
       '("error[E0282]: type annotations needed: no argument of `parsed` says what `T` is"
         0
         "error[E0282]: type annotations needed: no argument of `applied` says what `U` is"))
(check "a number that is no i32 is not taken for one"
       (refused (named 5000000000))
       "error: 5000000000 is no `i32`, which is what `named` takes a number for where nothing says its type")
(check "nor is what is no value of Rust's taken for one"
       (refused (named 1/2)) "error[E0282]: type annotations needed: no argument of `named` says what `T` is")
(check "a call with too many arguments, or too few"
       (list (refused (tally #(1))) (refused (tally #(1) 1 1)))
       '("error[E0061]: this function takes 2 arguments but 1 argument was supplied"
         "error[E0061]: this function takes 2 arguments but 3 arguments were supplied"))

(check "a function that is defined again is the new one, for all types"
       (progn (rust:eval "fn tally<T: PartialEq>(items: &[T], wanted: &T) -> usize { 100 + items.iter().filter(|i| *i == wanted).count() }"
                         :package :late-binding)
              (list (tally #(1 2 1) 1) (tally #("a") "a") (tally #(1.5d0) 1.5d0)))
       '(102 101 101))
(check "or with another signature"
       (progn (rust:eval "fn first_or<T: Clone, U>(of: &[T], otherwise: T, _: U) -> T { of.first().cloned().unwrap_or(otherwise) }"
                         :package :late-binding)
              (first-or #(5) 6 "x"))
       5)
(check "one that is generic no more is any other function, and one that comes to be generic is late bound"
       (progn (rust:eval "fn swell(by: i32) -> i32 { by + 1 } fn grown(by: i32) -> i32 { by + 1 }" :package :late-binding)
              (rust:eval "fn grown<T>(_: T) -> usize { std::mem::size_of::<T>() }" :package :late-binding)
              (list (swell 3) (grown 3) (grown 3d0)))
       '(4 4 8))
(check "a compilation that fails leaves the function as it was"
       (list (refused (rust:eval "fn grown<T>(_: T) -> usize { 1 } fn bad() -> i32 { \"\" }" :package :late-binding))
             (grown 3d0))
       '("error: mismatched types: expected `i32`, found `&str`" 8))
(check "its plain name is its own: an accessor that would have it has another"
       (progn (rust:eval "fn cask_staves<T>(_: T) -> i32 { 1 }" :package :late-binding)
              (rust:eval "struct Cask { staves: i32 } fn cask() -> Cask { Cask { staves: 30 } } fn staves(c: &Cask) -> i32 { c.staves }"
                         :package :late-binding)
              (list (funcall 'cask-staves (rust:eval "cask()" :package :late-binding))
                    (funcall 'cask-staves~2 (rust:eval "cask()" :package :late-binding))
                    (staves (rust:eval "cask()" :package :late-binding))))
       '(1 30 30))
(check "threads that call it at once all have it"
       (let ((threads (loop repeat 8 collect (sb-thread:make-thread
                                              (lambda () (list (named (bale.new #\a 1)) (named (bale.new 1 #\a))))))))
         (remove-duplicates (mapcar #'sb-thread:join-thread threads) :test #'equal))
       '(("main::Bale<char, i32>" "main::Bale<i32, char>")))

;;; A trait's method is called by one name already, that of a generic function of
;;; Lisp's. It is there for what no Rust has called it with, too.
(rust:eval "
pub trait Haul {
    fn tons(&self) -> i32;
    fn over<L: Haul>(&self, load: &L) -> bool { self.tons() > load.tons() }
    fn both(self, other: Self) -> (i32, i32) where Self: Sized { (self.tons(), other.tons()) }
    fn twice(&self) -> i32 { self.tons() * 2 }
}
impl<K, V> Haul for Bale<K, V> { fn tons(&self) -> i32 { std::mem::size_of::<V>() as i32 } }
impl Haul for i32 { fn tons(&self) -> i32 { *self } }
impl Haul for &str { fn tons(&self) -> i32 { self.len() as i32 } }
pub trait Stow<K> { fn stow(&mut self, key: K) -> String; }
impl Stow<i32> for Hold { fn stow(&mut self, key: i32) -> String { format!(\"by number, {key}\") } }
impl Stow<&str> for Hold { fn stow(&mut self, key: &str) -> String { format!(\"by name, {key}\") } }
" :package :late-binding)
(check "a method of a trait, for a type that no Rust calls it with"
       (list (haul.tons (bale.new "tea" 1.5d0)) (haul.tons (bale.new "tea" #\a)) (haul.tons 7) (haul.tons "four")
             (haul.twice (bale.new #\a 1.5d0)))
       '(8 4 7 4 16))
(check "one that is generic itself, and one that takes two of a kind"
       (list (haul.over (bale.new "tea" 1.5d0) 7) (haul.over 7 (bale.new "tea" 1.5d0)) (haul.both 3 4))
       '(t nil #(3 4)))
(check "and that of a trait which has types of its own"
       (list (stow.stow (hold) 3) (stow.stow (hold) "tea")) '("by number, 3" "by name, tea"))
(check "what has no such method is refused"
       (list (refused (haul.tons 1.5d0)) (refused (stow.stow (hold) 1.5d0)) (documentation 'haul.over 'function))
       '("error[E0277]: the trait bound `f64: Haul` is not satisfied"
         "error: no implementation of function `Stow::stow` takes `f64`"
         "fn Haul::over<L: Haul>(&self, load: &L) -> bool"))

;;; What is generic in a module, and in another crate, is exported if it is `pub`.
(rust:eval "
pub mod quay {
    pub fn most<T: PartialOrd + Copy>(of: &[T]) -> T { let mut m = of[0]; for x in of { if *x > m { m = *x; } } m }
    fn least<T: PartialOrd + Copy>(of: &[T]) -> T { let mut m = of[0]; for x in of { if *x < m { m = *x; } } m }
    pub struct Winch<T> { pub turns: T }
    impl<T: Copy> Winch<T> { pub fn of(turns: T) -> Winch<T> { Winch { turns } } fn turned(&self) -> T { self.turns } }
    mod inner { pub trait Reel { fn reel(&self) -> i32; fn by<T: Into<i32>>(&self, more: T) -> i32 { self.reel() + more.into() } }
                impl<T> Reel for super::Winch<T> { fn reel(&self) -> i32 { 5 } } }
    pub use inner::Reel;
}" :package :late-binding)
(flet ((status (name) (multiple-value-bind (sym status) (find-symbol name "LATE-BINDING.QUAY")
                        (and sym (fboundp sym) status)))
       (of (name &rest args) (apply (find-symbol name "LATE-BINDING.QUAY") args)))
  (check "a module's package exports it where it is `pub`"
         (mapcar #'status '("MOST" "LEAST" "WINCH.OF" "WINCH.TURNED"))
         '(:external :internal :external :internal))
  (check "and it is called there"
         (list (of "MOST" #(3 9 4)) (of "LEAST" #(1.5d0 0.5d0)) (of "WINCH.TURNED" (of "WINCH.OF" "x"))
               (of "REEL.REEL" (of "WINCH.OF" "x")) (of "REEL.BY" (of "WINCH.OF" "x") 2) (status "REEL.BY"))
         '(9 0.5d0 "x" 5 7 :external)))
(check "so is that of a crate, called with that crate's own types"
       (let ((sawn (lambda (length) (rust:ok-value (funcall (find-symbol "PLANK.SAWN" "RUST.PLANK") :oak length)))))
         (list (nth-value 1 (find-symbol "HEAVIEST" "RUST.PLANK"))
               (funcall (find-symbol "PLANK.LENGTH" "RUST.PLANK")
                        (rust:some-value (funcall (find-symbol "HEAVIEST" "RUST.PLANK")
                                                  (vector (funcall sawn 3) (funcall sawn 8) (funcall sawn 5)))))))
       '(:external 8))

;;; What is written in Rust, with its types.
(defmacro called (path &rest args) `(let ((rust:*crate-package* (find-package :late-binding))) (rust:call ,path ,@args)))
(check "a type that no value says is said with a turbofish"
       (list (called "parsed::<u8>" "12") (called "parsed::<u8>" "300") (called "parsed::<f64>" "1.5")
             (called "named::<i64>" 7) (called "tally::<String>" #() "x"))
       (list (rust:some 12) :none (rust:some 1.5d0) "i64" 100))
(check "or some of the types are"
       (list (called "applied::<_, String>" 3 (lambda (x) (format nil "~R" x)))
             (type-of (called "Bale::<_, u8>::new" "x" 4)))
       '("three" bale<&str*u8>))
(check "whatever a path of Rust's names is called so: a trait's function, a variant, one of the library's"
       (list (coerce (called "ToBytes::to_bytes" "ab") 'cl:list) (princ-to-string (called "Refusal::TooHeavy" 9)) (called "quay::most" #(1 2))
             (called "std::mem::size_of::<u64>") (called "i32::pow" 2 10) (called "std::cmp::max" 2 1))
       '((97 98) "9 bytes are too many" 2 8 1024 2))
(check "it is looked for in the package that is asked for"
       (refused (rust:call "named" 1)) "error[E0425]: cannot find value `named` in this scope")
(check "what is wrong with the path is said"
       (list (refused (called "nosuch" 1)) (refused (called "parsed::<Nosuch>" "1")) (refused (called "1 + 1"))
             (refused (called "ToBytes::to_bytes" 1.5d0)))
       '("error[E0425]: cannot find value `nosuch` in this scope"
         "error[E0425]: cannot find type `Nosuch` in this scope"
         "error: `rust:call` is given the path of a function, and not `1 + 1`"
         "error[E0277]: the trait bound `f64: ToBytes` is not satisfied"))
(check "a function that is defined again is called as it is now"
       (list (called "grown::<u8>" 1)
             (progn (rust:eval "fn grown<T>(_: T) -> &'static str { \"grown\" }" :package :late-binding)
                    (called "grown::<u8>" 1)))
       '(1 "grown"))

;;; What is in an Ok or a Some, or a condition.
(defmacro said-of (form)
  `(handler-case ,form
     (rust:returned-error (e) (list (princ-to-string e) (rust:returned-error-value e)))))
(rust:eval "
#[derive(Debug)] pub struct Mute(i32);
fn muted(x: i32) -> Result<i32, Mute> { if x > 0 { Ok(x) } else { Err(Mute(x)) } }
fn depth(text: &str) -> Result<i32, std::num::ParseIntError> { text.parse() }
fn boxed(text: &str) -> Result<i32, Box<dyn std::error::Error>> { Ok(text.parse::<i32>()?) }
fn worded(x: i32) -> Result<i32, String> { if x > 0 { Ok(x) } else { Err(format!(\"{x} is too few\")) } }
fn full() -> Result<(), Refusal> { Err(Refusal::Full) }
fn over_nought(x: i32) -> Option<i32> { if x > 0 { Some(x) } else { None } }
fn parsed_as_u8(text: &str) -> Option<u8> { parsed(text) }
" :package :late-binding)
(check "RUST:VALUE is what is in an Ok or a Some"
       (list (rust:value (depth "12")) (rust:value (over-nought 3)) (rust:value (parsed-as-u8 "7"))
             (rust:value (hold.load (hold) (bale.new "a" "b"))))
       '(12 3 7 1))
(check "for an Err it signals what the error's Display says, of a unit variant too"
       (let ((hold (hold)))
         (hold.load hold (bale.new "a" "b")) (hold.load hold (bale.new "a" "b"))
         (list (said-of (rust:value (hold.load hold (bale.new "a" "b"))))
               (said-of (rust:value (full)))
               (first (said-of (rust:value (hold.load (hold) (bale.new "a text of more" "than twelve")))))
               (said-of (rust:value (worded 0)))
               (first (said-of (rust:value (depth "x"))))
               (first (said-of (rust:value (boxed "x"))))
               (first (said-of (rust:value (called "worded" -1))))))
       '(("the hold is full" :full) ("the hold is full" :full) "25 bytes are too many"
         ("0 is too few" "0 is too few") "invalid digit found in string" "invalid digit found in string"
         "-1 is too few"))
(rust:eval "
mod dock {
    pub enum Lock { Full, Dry }
    impl std::fmt::Display for Lock { fn fmt(&self, f: &mut std::fmt::Formatter) -> std::fmt::Result { f.write_str(\"the lock is no use\") } }
}
pub struct Draught(i32);
impl std::str::FromStr for Draught { type Err = Refusal; fn from_str(_: &str) -> Result<Draught, Refusal> { Err(Refusal::Full) } }
pub trait Moor { fn moor(&self) -> Result<i32, Refusal>; }
impl Moor for i32 { fn moor(&self) -> Result<i32, Refusal> { Err(Refusal::Full) } }
impl<T> Moor for Winged<T> { fn moor(&self) -> Result<i32, Refusal> { Err(Refusal::Full) } }
pub struct Winged<T>(T);
impl<T> Winged<T> { fn new(x: T) -> Self { Winged(x) } fn furl(&self) -> Result<T, Refusal> { Err(Refusal::Full) } }
fn winged() -> Winged<i64> { let w = Winged::new(4); let _ = w.furl(); let _ = Moor::moor(&3); w }
" :package :late-binding)
(check "whichever enum has a variant of that name, since the function called says which it is of"
       (list (first (said-of (rust:value (full))))
             (first (said-of (rust:value (draught.from-str.from-str "3"))))
             (first (said-of (rust:value (i32.moor.moor 3))))
             (first (said-of (rust:value (moor.moor 3))))
             (first (said-of (rust:value (moor.moor (winged)))))
             (first (said-of (rust:value (winged.furl (winged)))))
             (first (said-of (rust:value (winged<i64>.furl (winged))))))
       (loop repeat 7 collect "the hold is full"))
(check "or its Debug, where it has no Display"
       (first (said-of (rust:value (muted 0)))) "Mute(0)")
(check "for a None it signals that"
       (said-of (rust:value (over-nought 0))) '("there is nothing in it: it is `None`" :none))
(check "the arguments are worked out once, and in their order"
       (let ((order '()))
         (flet ((noted (x) (push x order) x))
           (said-of (rust:value (worded (noted (- (noted 1) 1)))))
           (nreverse order)))
       '(1 0))
(check "it takes any form that gives one"
       (let ((given (rust:ok 4)) (refused (rust:err (rust:eval "Refusal::TooHeavy(3)" :package :late-binding))))
         (list (rust:value given) (first (said-of (rust:value refused)))))
       '(4 "3 bytes are too many"))
(check "what is neither is an error" (handler-case (rust:value 3) (type-error () :no)) :no)

;;; What Rust's `for` goes through.
(rust:eval "
pub struct Watches { next: u32 }
impl Iterator for Watches { type Item = u32; fn next(&mut self) -> Option<u32> { self.next += 1; if self.next < 5 { Some(self.next) } else { None } } }
fn watches() -> Watches { Watches { next: 0 } }
pub struct Fleet<T> { hulls: Vec<T> }
impl<T> Fleet<T> { pub fn of(hulls: Vec<T>) -> Fleet<T> { Fleet { hulls } } }
impl<'a, T> IntoIterator for &'a Fleet<T> { type Item = &'a T; type IntoIter = std::slice::Iter<'a, T>; fn into_iter(self) -> Self::IntoIter { self.hulls.iter() } }
pub struct Cargo { bales: Vec<i32> }
fn cargo() -> Cargo { Cargo { bales: vec![4, 5] } }
impl IntoIterator for Cargo { type Item = i32; type IntoIter = std::vec::IntoIter<i32>; fn into_iter(self) -> Self::IntoIter { self.bales.into_iter() } }
fn evens() -> impl Iterator<Item = i32> { (0..7).filter(|n| n % 2 == 0) }
" :package :late-binding)
(defmacro each (form) `(let ((all '())) (rust:do-each (x ,form) (push x all)) (nreverse all)))
(check "RUST:DO-EACH goes through an iterator that a crate wrote for itself, and what one is made from"
       (let ((fleet (fleet.of (vector "Tern" "Skua"))))
         (list (each (watches)) (each fleet) (each fleet) (each (cargo)) (each (rust:eval "2..5" :package :late-binding))))
       '((1 2 3 4) ("Tern" "Skua") ("Tern" "Skua") (4 5) (2 3 4)))
(check "and what the library has: a vector, an iterator, an Option, a map"
       (list (each #(1 2)) (each (evens)) (each (rust:some 3)) (each :none)
             (each (rust:eval "std::collections::BTreeMap::from([(1, 'a'), (2, 'b')])" :package :late-binding))
             (each (rust:eval "std::collections::HashMap::from([(1, 'a')])" :package :late-binding)))
       '((1 2) (0 2 4 6) (3) () (#(1 #\a) #(2 #\b)) (#(1 #\a))))
(check "RETURN leaves it, and it has a value as DOLIST does"
       (list (rust:do-each (x (watches)) (when (= x 3) (return :found)))
             (let ((n 0)) (rust:do-each (x (watches) n) (incf n x))))
       '(:found 10))
(check "what is no such thing is refused"
       (refused (rust:do-each (x (hold)) x))
       "error[E0277]: `Hold` is not an iterator")

;;; An `async fn` gives Lisp a future. What polls it is Rust, and what it gives
;;; is read off it as the type of any value is.
(rust:eval "
use std::{future::Future, pin::{pin, Pin}, task::{Context, Poll, Waker}};
pub struct Tide(u32);
impl Future for Tide { type Output = ();
    fn poll(mut self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<()> {
        if self.0 == 0 { return Poll::Ready(()); }
        self.0 -= 1; cx.waker().wake_by_ref(); Poll::Pending } }
pub async fn slack(hours: u32) -> u32 { Tide(hours).await; hours * 2 }
pub async fn cleared(ship: &str) -> Result<String, Refusal> {
    let waited = slack(2).await;
    if ship.is_empty() { return Err(Refusal::TooHeavy(waited as usize)); }
    Ok(format!(\"{ship} after {waited}\")) }
pub async fn told(tell: impl Fn(u32) -> u32) -> u32 { tell(slack(1).await) + tell(slack(2).await) }
pub fn finished<F: Future>(future: F) -> F::Output {
    let mut future = pin!(future); let mut cx = Context::from_waker(Waker::noop());
    loop { if let Poll::Ready(value) = future.as_mut().poll(&mut cx) { return value; } } }
" :package :late-binding)
(check "what an `async fn` gives is a future, and nothing of it is run until it is polled"
       (let* ((told '()) (future (told (lambda (n) (push n told) n))))
         (list told (finished future) (reverse told)))
       '(() 6 (2 4)))
(check "a generic function of Rust's takes one from Lisp, and what is in it is of its type"
       (list (finished (slack 4)) (rust:value (finished (cleared "Tern"))) 
             (first (said-of (rust:value (finished (cleared ""))))) (called "finished" (slack 1)))
       '(8 "Tern after 4" "4 bytes are too many" 2))
(check "the Lisp of one is shown with its waits in it, as it is before it is cut"
       (labels ((waits (form) (cond ((atom form) 0)
                                    ((member (first form) '(clrust.runtime:await clrust.runtime:await-poll)) 1)
                                    (t (loop for rest = form then (cdr rest) while (consp rest) sum (waits (car rest)))))))
         (mapcar (lambda (name) (waits (get name 'clrust::lisp-code))) '(slack cleared told finished)))
       '(1 1 2 0))
(check "and what it is says what it gives"
       (documentation 'cleared 'function)
       "fn cleared(ship: &str) -> impl Future<Output = Result<String, Refusal>>")
(in-package :clrust-interop-test)

;;; What a long row is gone through by is made as it is asked for: to look for
;;; the first window of it that will do is not to make them all.
(rust:rust "
fn first_rise(row: &[u32]) -> Option<usize> { row.windows(2).position(|pair| pair[0] < pair[1]) }
fn last_chunk(row: &[u32]) -> Option<&[u32]> { row.chunks(3).next_back() }
fn first_whole(row: &[u32]) -> Option<&[u32]> { row.rchunks_exact(4).next() }
fn ends(row: &[u32]) -> (usize, usize, usize) {
    let mut runs = row.windows(3);
    (runs.len(), runs.next().unwrap().len(), { runs.next_back(); runs.nth(1).map_or(0, |run| run[0] as usize) })
}
")
(let ((row (coerce (loop for i below 100000 collect (if (= i 7) 9 (if (< i 7) 0 i))) 'simple-vector)))
  (check "the first window of a long row that will do is found without the others"
         (makes-little (rust:value (first-rise row))) '(6 :little))
  (check "and the last piece of it, and the first from its end"
         (makes-little (progn (last-chunk row) (first-whole row) (ends row))) '(#(99998 3 0) :little)))

;;; A program is started without a copy of this process where SBCL can do that
;;; and it does all that was asked: see POSIX-SPAWN-P.
(rust:rust "
use std::process::Command;
fn by_name() -> Command { let mut c = Command::new(\"ls\"); c.arg(\"-l\").env(\"SEA\", \"calm\"); c }
fn by_place() -> Command { let mut c = Command::new(\"/bin/ls\"); c.env_clear(); c }
fn elsewhere() -> Command { let mut c = by_name(); c.current_dir(\"/\"); c }
fn on_another_path() -> Command { let mut c = by_name(); c.env(\"PATH\", \"/bin\"); c }
fn on_no_path() -> Command { let mut c = Command::new(\"ls\"); c.env_clear(); c }
")
(check "what starts quickly, and what SBCL has to fork for"
       (map 'vector #'clrust.runtime::posix-spawn-p
            (vector (by-name) (by-place) (elsewhere) (on-another-path) (on-no-path)))
       (let ((quickly clrust.runtime::**posix-spawn**)) (vector quickly quickly nil nil nil)))

;;; What Rust copies is copied by a function of its type, and not by looking at
;;; what is in it. Lisp can call that as well.
(rust:rust "
#[derive(Clone, Copy, Debug, PartialEq)] struct Shoal { depth: u32, sand: bool }
#[derive(Clone, Copy, Debug, PartialEq)] struct Strait { left: Shoal, right: Shoal, width: (f64, Shoal) }
#[derive(Clone, Copy, Debug, PartialEq)] enum Water { Deep, Flat(Shoal), Between { strait: Strait, row: [Shoal; 2] } }
#[derive(Clone, Copy, Debug, PartialEq)] struct Both<T> { one: T, two: Option<T> }
#[derive(Debug, PartialEq)] struct Kelp { at: Shoal }
impl Clone for Kelp { fn clone(&self) -> Kelp { *self } }
impl Copy for Kelp {}
fn a_strait(depth: u32) -> Strait { let s = Shoal { depth, sand: true }; Strait { left: s, right: s, width: (1.5, s) } }
fn all_kinds(strait: Strait) -> u32 {
    let mut water = [Water::Deep, Water::Flat(strait.left), Water::Between { strait, row: [strait.right; 2] }];
    let first = water;
    if let Water::Between { strait, row } = &mut water[2] { strait.width.1.depth = 1; row[0].depth = 2; }
    let both = Both { one: strait, two: Some(strait) };
    let mut other = both;
    other.one.left.depth = 3;
    if let Some(s) = &mut other.two { s.left.depth = 4; }
    let result: Result<Shoal, (Shoal, u8)> = Err((strait.left, 1));
    let again = result;
    let buoy = Kelp { at: strait.left };
    let mut moved = buoy;
    moved.at.depth += 5;
    if buoy == moved { return 0; }
    (first != water) as u32 + (both != other) as u32 + (again == result) as u32 + both.two.unwrap().left.depth
}
")
(check "no copy is made by looking at what is there"
       (let ((looked 0))
         (sb-int:encapsulate 'clrust.runtime:copy-value 'looks
                             (lambda (f &rest arguments) (incf looked) (apply f arguments)))
         (unwind-protect (vector (all-kinds (a-strait 40)) looked)
           (sb-int:unencapsulate 'clrust.runtime:copy-value 'looks)))
       #(43 0))
(let* ((strait (a-strait 6)) (other (copy-strait strait)))
  (setf (shoal-depth (strait-left other)) 7)
  (check "a struct that Rust copies has a copier for Lisp"
         (vector (shoal-depth (strait-left strait)) (shoal-depth (strait-left other))) #(6 7)))

;;; A struct of one number that is marked `#[repr(transparent)]` is that number.
;;; Lisp makes one and looks into it as it does with any other, and sees what it is.
(defpackage :clrust-interop-numbers (:use :cl) (:import-from :clrust-interop-test #:check))
(in-package :clrust-interop-numbers)
(rust:rust "
use std::marker::PhantomData;
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)] #[repr(transparent)] struct Fathom(u32);
#[derive(Clone, Copy, Debug, PartialEq)] #[repr(transparent)] struct Heading { degrees: f64 }
#[derive(Clone, Copy, Debug)] #[repr(transparent)] struct Mark<T>(u8, PhantomData<T>);
#[derive(Debug)] #[repr(transparent)] struct Flare(u8);
impl Drop for Flare { fn drop(&mut self) {} }
#[derive(Clone, Copy, Debug)] struct Plain(u32);
trait Sounded { fn sounded(&self) -> String; }
impl Sounded for Fathom { fn sounded(&self) -> String { format!(\"{} deep\", self.0) } }
fn deeper(at: Fathom) -> Fathom { Fathom(at.0 + 1) }
fn sink(at: &mut Fathom) { at.0 += 10; }
fn all_deeper(row: &mut [Fathom]) { for at in row.iter_mut() { sink(at); *at = deeper(*at); } }
fn turned(by: Heading) -> Heading { Heading { degrees: by.degrees + 90.0 } }
fn of_text(at: u8) -> Mark<String> { Mark(at, PhantomData) }
fn flare() -> Flare { Flare(3) }
fn plain() -> Plain { Plain(4) }
fn heard(at: &dyn Sounded) -> String { at.sounded() }
fn hear(at: Fathom) -> String { heard(&at) }
fn as_it_is_shown(at: Fathom) -> String { format!(\"{at:?} {:?}\", Some(at)) }
")
(check "a struct that is a number is made, looked into and set as any other"
       (let ((fathom (make-fathom 5)) (heading (make-heading :degrees 1.5d0)) (row (vector 1 2)))
         (setf (fathom-0 fathom) 6)
         (incf (fathom-0 (aref row 0)))
         (all-deeper row)
         (let ((place 1))
           (sink (rust:locative place))
           (vector fathom (deeper fathom) (heading-degrees (turned heading)) row place (of-text 9))))
       #(6 7 91.5d0 #(13 13) 11 9))
(check "it has no class, and one that is not marked, or that is dropped, has"
       (vector (find-class 'fathom nil) (find-class 'heading nil) (fboundp 'fathom-p)
               (and (typep (flare) 'flare) t) (and (typep (plain) 'plain) t))
       #(nil nil nil t t))
(check "but the compiler knows what it is"
       (vector (hear 4) (as-it-is-shown 7)) #("4 deep" "Fathom(7) Some(Fathom(7))"))
(rust:rust "
fn seen(row: &mut [u32]) -> &mut [Fathom] {
    unsafe { std::slice::from_raw_parts_mut(row.as_mut_ptr().cast::<Fathom>(), row.len()) }
}")
(check "a row of them is a row of numbers"
       (let* ((row (vector 3 4)) (fathoms (seen row)))
         (setf (fathom-0 (aref fathoms 1)) 9)
         (sink (rust:locative (aref fathoms 0)))
         row)
       #(13 9))
;; (what was compiled with it as a number would never see that it goes)
(check "what it does when it is dropped is written where it is"
       (handler-case (progn (rust:rust "impl Drop for Fathom { fn drop(&mut self) {} }") :taken)
         (error (e) (and (search "is the number in it" (princ-to-string e)) :refused)))
       :refused)
;; one that is marked later, and one that is marked no longer
(defvar *plains* '())
(defmacro see-plain ()
  "What is known of a Plain by now: one that Rust made, and one that Lisp did, set."
  '(push (vector (plain-0 (plain)) (let ((it (make-plain 4))) (setf (plain-0 it) 5) (plain-0 it))
                 (and (typep (plain) 'integer) t))
    *plains*))
(see-plain)
(rust:rust "#[derive(Clone, Copy, Debug)] #[repr(transparent)] struct Plain(u32);
fn plain() -> Plain { let mut p = Plain(6); p.0 += 1; p }")
(see-plain)
(rust:rust "#[derive(Clone, Copy, Debug)] struct Plain(u32);
fn plain() -> Plain { let mut p = Plain(7); p.0 += 1; p }")
(see-plain)
(check "a struct becomes a number when it is marked, and the other way round"
       (coerce (reverse *plains*) 'vector)
       #(#(4 5 nil) #(7 5 t) #(8 5 nil)))
;;; ------------------------------------------------------------------
;;; An array behind a reference may be a part of a row: docs/adr/0045
(defpackage :clrust-interop-parts (:use :cl) (:import-from :clrust-interop-test #:check))
(in-package :clrust-interop-parts)
(rust:rust "
fn tag(frame: &[u8]) -> Option<&[u8; 3]> { frame.first_chunk() }
fn clear(tag: &mut [u8; 3]) -> [u8; 3] { let was = *tag; *tag = [0; 3]; was }
fn swapped(a: &mut [u8; 3], b: &mut [u8; 3]) { std::mem::swap(a, b); }
fn twice(tag: [u8; 3]) -> [u8; 3] { tag.map(|n| n * 2) }
")
(check "Lisp is handed the part, and what it changes there is changed in the row"
       (let* ((frame (vector 7 8 9 10)) (tag (rust:some-value (tag frame))))
         (setf (aref tag 1) 80)
         (vector tag frame (tag (vector 1 2))))
       #(#(7 80 9) #(7 80 9 10) :none))
(check "a vector of any kind that Lisp has is taken for one that is lent"
       (let ((row (vector 1 2 3 4 5 6 7))
             (grown (make-array 3 :adjustable t :fill-pointer 3 :initial-contents '(7 8 9))))
         (flet ((part (at) (make-array 3 :displaced-to row :displaced-index-offset at)))
           (let ((was (clear (part 1))))
             (swapped (part 4) grown)
             (vector (and (typep was '(simple-vector 3)) was) row (clear grown) grown))))
       #(#(2 3 4) #(1 0 0 0 7 8 9) #(5 6 7) #(0 0 0)))
(check "what is copied out of a part is an array as a value is"
       (let ((was (clear (rust:some-value (tag (vector 1 2 3 4))))))
         (twice was))
       #(2 4 6))
;;; to_int_unchecked of what does not fit: rustc's answer is the processor's, but to 128 bits
;;; no processor has an instruction. (What is undefined is for no program of the tests.)
(defpackage :clrust-interop-unchecked (:use :cl) (:import-from :clrust-interop-test #:check))
(in-package :clrust-interop-unchecked)
(check "a float that no integer of 128 bits holds stops at the ends, whatever the processor"
       (flet ((cut (x signed) (clrust.runtime::float-to-int-unchecked x 128 signed)))
         (vector (cut -1.5d0 nil) (cut 1d39 nil) (cut -1d39 t) (cut 1d39 t)
                 (cut (rust:eval "f64::NAN") t)))
       (vector 0 (1- (ash 1 128)) (- (ash 1 127)) (1- (ash 1 127)) 0))
(in-package :clrust-interop-test)

(format t "~:[FAIL~;ok  ~] interop (~D checks~@[, ~D failed~])~%"
        (zerop *failures*) *checks* (and (plusp *failures*) *failures*))
(sb-ext:exit :code (if (zerop *failures*) 0 1))
