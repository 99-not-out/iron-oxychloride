;;;; compiled.lisp -- Rust inside a Lisp source file that is compiled to a
;;;; fasl, which is then loaded into a Lisp that never saw the source. What
;;;; the fasl holds has to stand on its own there: the Lisp functions and
;;;; structs made for each set of types the generic code is used with, and
;;;; what the Rust compiler needs to know to compile more Rust against them.
;;;;
;;;; tests/run.sh compiles this file (twice in one Lisp, since by the second
;;;; time that Lisp has already made everything once), then starts another
;;;; Lisp, loads the fasl into it and calls RUN.

(defpackage :clrust-compiled-test (:use :cl) (:export #:run))
(in-package :clrust-compiled-test)

(rust:rust "
#[derive(Debug, Clone, PartialEq)]
struct Reading<T> { at: u32, value: T }

impl<T: Copy> Reading<T> {
    fn later(&self, by: u32) -> Reading<T> { Reading { at: self.at + by, value: self.value } }
}

trait Scaled { fn scaled(&self, by: f64) -> f64; }

impl<T: Copy + Into<f64>> Scaled for Reading<T> {
    fn scaled(&self, by: f64) -> f64 { self.value.into() * by }
}

fn mid<T: PartialOrd + Copy>(a: T, b: T, c: T) -> T {
    if (a <= b && b <= c) || (c <= b && b <= a) {
        b
    } else if (b <= a && a <= c) || (c <= a && a <= b) {
        a
    } else {
        c
    }
}

fn plain(n: i32) -> i32 { n + 1 }

fn first_run() -> i32 {
    let r = Reading { at: 1, value: 20 };
    mid(r.later(2).at as i32, r.value, plain(6))
}
")

;;; A second form in the same file. What the first one made is there to use,
;;; with the types it was used with and with new ones.
(rust:rust "
fn second_run() -> f64 {
    mid(1.5, 0.5, 2.5)
        + Reading { at: 0, value: 0.25 }.later(1).value
        + Reading { at: 0, value: 2i32 }.scaled(10.0)
}
")

;;; Readers and writers, their errors, and a string of bytes: all of it has
;;; to be something a fasl can hold.
(rust:rust "
use std::io::{self, Read, Write};

fn stamp(out: &mut dyn Write, n: u32) -> io::Result<()> {
    out.write_all(b\"no. \")?;
    writeln!(out, \"{:04}\", n)
}

fn kind_name(e: &io::Error) -> &'static str {
    match e.kind() {
        io::ErrorKind::NotFound => \"missing\",
        io::ErrorKind::InvalidData => \"garbled\",
        _ => \"other\",
    }
}

fn garbled() -> io::Error {
    let mut text = String::new();
    let mut bytes: &[u8] = &[b'a', 0xff];
    bytes.read_to_string(&mut text).unwrap_err()
}

fn absent() -> io::Error { std::fs::read(\"no/such/file/as.this\").unwrap_err() }
")

;;; Modules: the packages that they are have to be there, with what they
;;; export, before the rest of the fasl is.
(rust:rust "
mod mill {
    pub const STONES: u32 = 2;

    #[derive(Debug, Clone, PartialEq)]
    pub struct Sack { pub kilos: u32, sealed: bool }

    impl Sack {
        pub fn filled(kilos: u32) -> Sack { Sack { kilos, sealed: true } }
        pub fn halves(&self) -> (u32, u32) {
            (self.kilos / STONES, self.kilos - self.kilos / STONES)
        }
    }

    pub fn grind(kilos: u32) -> u32 { bran(kilos) * STONES }
    fn bran(kilos: u32) -> u32 { kilos / 10 }

    pub mod loft {
        pub fn space(sacks: &[super::Sack]) -> usize { 8 - sacks.len() }
    }
}

fn milled() -> u32 { mill::grind(50) + mill::Sack::filled(9).halves().1 }
")

;;; Names. The Lisp that compiles this file has seen more of the crate than
;;; one that loads the fasl will have: here a struct, which is entered before
;;; the form that declares it again beside a function that would have the
;;; name of its accessor. So where the file is compiled the accessor has the
;;; name already, and the function moves aside; a Lisp that had only the form
;;; would name the two the other way round. The fasl says which has which.
(eval-when (:compile-toplevel)
  (rust:eval "#[derive(Clone, Copy)] struct Quay { length: u32 }" :package :clrust-compiled-test))

(rust:rust "
#[derive(Clone, Copy)] struct Quay { length: u32 }
fn quay_length(q: Quay) -> u32 { q.length + 1000 }
fn longer(q: Quay) -> u32 { quay_length(q) + 1 }
")

(defvar *failures* 0)
(defvar *checks* 0)

(defmacro check (description form expected)
  `(let ((got (handler-case ,form
                (error (e) (list :signaled (type-of e) (princ-to-string e))))))
     (incf *checks*)
     (unless (equalp got ,expected)
       (incf *failures*)
       (format t "FAIL ~A~%  expected: ~S~%  got:      ~S~%" ,description ,expected got))))

(defun rust (source)
  (rust:eval source :package :clrust-compiled-test))

(defun run ()
  (check "the functions of the first form" (first-run) 7)
  (check "and of the second" (second-run) 21.75d0)
  (check "a function made for one set of types is in the fasl"
         (list (mid<i32> 3 1 2) (mid<f64> 3d0 1d0 2d0))
         '(2 2d0))
  (check "so are the structs"
         (let ((r (reading<i32>.later (make-reading<i32> :at 1 :value 5) 2)))
           (list (reading<i32>-at r) (reading<i32>-value r) (princ-to-string r)))
         '(3 5 "#<Reading { at: 3, value: 5 }>"))
  (check "and the impls made for them"
         (scaled.scaled (make-reading<i32> :at 0 :value 3) 0.5d0)
         1.5d0)
  ;; the Rust compiler in this Lisp knows what the fasl defined
  (check "new Rust calls what was compiled" (rust "first_run() + plain(1)") 9)
  (check "it uses a generic function with the types the fasl has"
         (rust "mid(10, 30, 20)") 20)
  (check "and with types of its own"
         (list (fboundp 'mid<char>) (rust "mid('a', 'c', 'b')") (and (fboundp 'mid<char>) t))
         '(nil #\b t))
  (check "likewise a generic struct, and the impl for it"
         (list (rust "Reading { at: 3, value: 1u8 }.later(4).at")
               (rust "Reading { at: 3, value: 1.5f32 }.scaled(2.0)"))
         '(7 3d0))
  (check "a bound is still a bound"
         (handler-case (progn (rust "mid(String::new(), String::new(), String::new())") :compiled)
           (rust:rust-compile-error (e)
             (let ((text (princ-to-string e)))
               (subseq text 0 (position #\Newline text)))))
         "error: the trait bound `String: Copy` is not satisfied; `mid` requires it")
  (check "readers, writers and their errors come through a fasl"
         (list (with-output-to-string (out) (stamp out 42))
               (kind-name (garbled)) (princ-to-string (garbled))
               (kind-name (absent)) (princ-to-string (absent)))
         (list (format nil "no. 0042~%")
               "garbled" "stream did not contain valid UTF-8"
               "missing" "No such file or directory (os error 2)"))
  (check "and new Rust uses them"
         (rust "{ let mut out: Vec<u8> = Vec::new(); stamp(&mut out, 7).unwrap(); out.len() }")
         9)
  (check "a module's package is in the fasl, with what it exports"
         (list (mill:grind 50) (mill:sack-kilos (mill:sack.filled 9)) (mill.loft:space (vector))
               (milled))
         '(10 9 8 15))
  (check "and with what it does not"
         (mapcar (lambda (name) (nth-value 1 (find-symbol name "CLRUST-COMPILED-TEST.MILL")))
                 '("GRIND" "BRAN" "MAKE-SACK" "SACK-KILOS" "SACK-SEALED"))
         '(:external :internal :internal :external :internal))
  (check "where the fasl is loaded, the crate's package knows the module by its path"
         (package-name (cdr (assoc "MILL.LOFT"
                                   (sb-ext:package-local-nicknames (find-package :clrust-compiled-test))
                                   :test #'string=)))
         "CLRUST-COMPILED-TEST.MILL.LOFT")
  (check "new Rust names what a module of the fasl has"
         (rust "mill::grind(70) + mill::loft::space(&[mill::Sack::filled(1)]) as u32") 21)
  (check "and may not name what the module keeps to itself"
         (handler-case (progn (rust "mill::bran(70)") :compiled)
           (rust:rust-compile-error (e)
             (let ((text (princ-to-string e)))
               (subseq text 0 (position #\Newline text)))))
         "error[E0603]: function `bran` is private")
  (check "what the fasl defines is called, by new Rust as well, what it was called where the fasl was made"
         (let ((quay (make-quay :length 5)))
           (list (quay-length quay) (quay-length~2 quay) (longer quay)
                 (rust "quay_length(Quay { length: 5 })")
                 (rust "longer(Quay { length: 7 }) + Quay { length: 2 }.length")))
         '(5 1005 1006 1005 1010))
  ;; A fasl from a Lisp where a thing had another name than it has in this one
  ;; would define that thing twice, or one thing over another: it is refused
  ;; before anything of it is defined. (What a fasl says of the names is a
  ;; list, and here is one that says what is not so.)
  (flet ((refused (source names)
           (handler-case (progn (clrust::declare-source source "CLRUST-COMPILED-TEST" names)
                                :declared)
             (rust:rust-compile-error (e)
               (let ((text (princ-to-string e)))
                 (subseq text 0 (position #\Newline text)))))))
    (check "a fasl that was made where a function had another name than it has here is refused"
           (list (refused "fn plain(n: i32) -> i32 { n + 2 }"
                          '((((:function :package "CLRUST-COMPILED-TEST") "plain" "PLAIN")
                             . "PLAIN~2")))
                 (rust "plain(1)"))
           '("error: this was compiled where `plain` is PLAIN~2 in Lisp, and here it is PLAIN: compile it again in this Lisp"
             2))
    (check "and one that was made where a function had the name that another thing has here"
           (list (refused "fn mended(n: i32) -> i32 { n + 3 }"
                          '((((:function :package "CLRUST-COMPILED-TEST") "mended" "MENDED")
                             . "PLAIN")))
                 (handler-case (progn (rust "mended(1)") :compiled)
                   (rust:rust-compile-error (e)
                     (let ((text (princ-to-string e)))
                       (subseq text 0 (position #\Newline text)))))
                 (rust "plain(1)"))
           '("error: this was compiled where `mended` is PLAIN in Lisp, and here that is `plain`: compile it again in this Lisp"
             "error[E0425]: cannot find function `mended` in this scope"
             2)))
  (format t "~:[FAIL~;ok  ~] compiled (~D checks~@[, ~D failed~])~%"
          (zerop *failures*) *checks* (and (plusp *failures*) *failures*))
  (sb-ext:exit :code (if (zerop *failures*) 0 1)))
