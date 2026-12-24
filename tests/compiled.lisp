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
  (format t "~:[FAIL~;ok  ~] compiled (~D checks~@[, ~D failed~])~%"
          (zerop *failures*) *checks* (and (plusp *failures*) *failures*))
  (sb-ext:exit :code (if (zerop *failures*) 0 1)))
