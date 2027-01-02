;;;; impls.lisp -- which of the library's types implement which of its traits
;;;; (docs/adr/0021). tests/impls.expected holds what rustc says of every pair
;;;; of a type and a bound: tests/impls.py writes it. Here the compiler is
;;;; asked the same of each pair, as a program asks it, and has to agree:
;;;;
;;;;     fn need<T: ?Sized + BOUND>() {}
;;;;     fn main() { need::<TYPE>(); }
;;;;
;;;; is compiled where rustc says that TYPE meets BOUND, and is refused where
;;;; rustc says that it does not. Where the file has what rustc says of a pair
;;;; that does not hold, the compiler has to say the same: the number of the
;;;; error and its first line. The few pairs of which it says something else
;;;; are listed here with the reason, and docs/known-gaps.md has them: one
;;;; that is listed and no longer differs fails the check. It looks as well
;;;; at what declaring all those impls leaves behind in the compiler. Run by
;;;; tests/run.sh:
;;;;
;;;;   sbcl --non-interactive --load tests/impls.lisp
;;;;
;;;; CLRUST_IMPLS=all prints every pair that differs, and not the first forty.

(require :asdf)
(asdf:load-asd (merge-pathnames "../clrust.asd" (or *load-truename* *default-pathname-defaults*)))
(handler-bind ((warning #'muffle-warning))
  (asdf:load-system :clrust))

(defpackage :clrust-impls-test (:use :cl))
(in-package :clrust-impls-test)

(defvar *here* (merge-pathnames "../" (make-pathname :name nil :type nil :defaults *load-truename*)))

(defun split-tabs (line)
  (loop with start = 0
        for tab = (position #\Tab line :start start)
        collect (subseq line start tab)
        while tab
        do (setf start (1+ tab))))

(defun read-expected ()
  "What tests/impls.expected says: the `use` lines, the types, for each bound
the types that meet it, in the order of the file, and what rustc says of some
pairs that do not hold, each (bound type number words)."
  (let ((uses '()) (types '()) (bounds '()) (said '()) (section nil))
    (with-open-file (in (merge-pathnames "tests/impls.expected" *here*))
      (loop for line = (read-line in nil)
            while line
            do (cond ((zerop (length line)))
                     ((char= (char line 0) #\Tab)
                      (let ((entry (subseq line 1)))
                        (cond ((equal section "use") (push entry uses))
                              ((equal section "types") (push entry types))
                              ((equal section "said") (push (split-tabs entry) said))
                              (t (push entry (cdr (first bounds)))))))
                     (t (setf section line)
                        (unless (member line '("use" "types" "said") :test #'string=)
                          (push (list line) bounds))))))
    (values (nreverse uses) (nreverse types)
            (mapcar (lambda (entry) (cons (car entry) (reverse (cdr entry)))) (nreverse bounds))
            (nreverse said))))

(defparameter *local* '("struct Flint;" "trait Never {}")
  "What the pairs of the `said` part are about, with the library: a struct
that implements nothing, and a trait that nothing implements.")

(defun words-of (text)
  "The names in TEXT, a line of Rust."
  (flet ((in-name-p (c) (or (alphanumericp c) (char= c #\_))))
    (loop with end = 0
          for start = (position-if #'in-name-p text :start end)
          while start
          do (setf end (or (position-if-not #'in-name-p text :start start) (length text)))
          collect (subseq text start end))))

(defvar *names-of-uses* (make-hash-table :test 'equal)
  "The names in each `use` line that was asked about.")

(defun those-named (uses text)
  "The lines of USES that bring in a name that is in TEXT. A program with all
of them takes most of its time to read them."
  (let ((words (words-of text)))
    (remove-if-not (lambda (line)
                     (let ((names (or (gethash line *names-of-uses*)
                                      (setf (gethash line *names-of-uses*) (words-of line)))))
                       (intersection names words :test #'string=)))
                   uses)))

(defun meets-p (uses type bound)
  "Does the compiler take a program that needs TYPE to meet BOUND? The second
value is the first line of what it said, where it did not."
  (let ((asked (format nil "fn need<T: ?Sized + ~A>() {}~%fn main() { need::<~A>(); }~%" bound type)))
    (flet ((met (uses)
             (handler-case
                 (handler-bind ((warning #'muffle-warning))
                   (clrust::compiled-forms (format nil "~{~A~%~}~A" uses asked)
                                           :package :clrust-impls-test)
                   (values t nil))
               (error (e)
                 (let ((text (princ-to-string e)))
                   (values nil (subseq text 0 (position #\Newline text))))))))
      (multiple-value-bind (met text) (met (those-named uses asked))
        ;; (a name that is not there is no answer: then all of them are brought in)
        (if (or met (not (or (search "cannot find" text) (search "undeclared" text)
                             (search "unresolved" text))))
            (values met text)
            (met uses))))))

(defun replace-all (text old new)
  (with-output-to-string (out)
    (loop with start = 0
          for at = (search old text :start2 start)
          do (write-string text out :start start :end (or at (length text)))
          while at
          do (write-string new out)
             (setf start (+ at (length old))))))

(defun as-a-program-has-it (words)
  "WORDS of rustc's, with the lifetime that the pairs give a type left out.
A type cannot be named here without one, and `'static` is what is written; in
a program a guard has a lifetime that nobody wrote, which rustc writes `'_`,
and a `&str` has none to write. (What a `dyn` type is to outlive is not one
of these: rustc writes that `'static` of its own accord.)"
  (replace-all (replace-all (replace-all words "&'static " "&") "<'static" "<'_")
               ", 'static" ", '_"))

(defparameter *known-differences*
  '(("Read" "VecDeque<u8>" "a queue of bytes is not read from here: the library has not that yet")
    ("BufRead" "VecDeque<u8>" "the same")
    ("Write" "VecDeque<u8>" "nor written to")
    ("BitAnd" "Ipv4Addr" "an address is masked as the number that it is, `ip.to_bits() & mask`")
    ("BitAnd" "Ipv6Addr" "the same")
    ("BitOr" "Ipv4Addr" "the same") ("BitOr" "Ipv6Addr" "the same")
    ("Not" "Ipv4Addr" "the same") ("Not" "Ipv6Addr" "the same")
    ("BitAndAssign" "Ipv4Addr" "the same") ("BitAndAssign" "Ipv6Addr" "the same")
    ("BitOrAssign" "Ipv4Addr" "the same") ("BitOrAssign" "Ipv6Addr" "the same")
    ("FromStr" "CString" "text for C is made by `CString::new`, and not by `parse`")
    ("Index<RangeFull>" "CString" "nor is it cut by a range: `to_bytes_with_nul` is")
    ("Index<RangeFrom<usize>>" "CStr" "the same")
    ("Into<Box<dyn Error>>" "Box<dyn Error + Send + Sync>"
     "Send and Sync are read and not kept, so the two types are one")
    ("DerefMut" "Pin<Box<dyn Future<Output = u8>>>"
     "nothing here says that a type is not `Unpin`, so any may be written to through its `Pin`")
    ("FromRawFd" "TcpStream" "a connection is a socket of SBCL's, which is not made of a number here")
    ("FromRawFd" "TcpListener" "the same") ("IntoRawFd" "TcpStream" "nor given up for one")
    ("IntoRawFd" "TcpListener" "the same")
    ("FromRawFd" "Stdio" "a `File` is made of the number, and a `Stdio` of that"))
  "The pairs of which the compiler does not answer as rustc does, and why:
each (bound type reason). docs/known-gaps.md says the same. One that is
answered alike after all fails the check, so that the list holds nothing that
is no longer so.")

(defparameter *said-differently*
  '(("Never" "Box<dyn Error + Send + Sync>"
     "Send and Sync are read and not kept: docs/known-gaps.md")
    ("Never" "Box<dyn Any + Send>" "the same")
    ("Never" "Box<dyn Future<Output = u8> + Unpin>" "nor is `Unpin`")
    ("Never" "Ready<u8>" "rustc writes the path of a name that `Poll` has as well, `std::future::Ready`")
    ("Never" "Pending<u8>" "the same") ("Never" "&mut Ready<u8>" "the same")
    ("Never" "dyn Any" "nor is the `'static` that a `dyn` type has where nothing else is said")
    ("Never" "&dyn Any" "the same")
    ("MetadataExt" "Flint" "rustc writes the path of a name that other systems' modules have as well")
    ("Into<Box<dyn Error>>" "Flint"
     "a `dyn` type that a declaration names has a `'static` there, which rustc says and which is not kept"))
  "The pairs of which the compiler does not say what rustc says, and why:
each (bound type reason). One that is said alike after all fails the check,
so that the list holds nothing that is no longer so.")

(defun differently-said (uses said)
  "The entries of SAID of which the compiler says something else than rustc:
each (bound type rustc here). And the entries of *SAID-DIFFERENTLY* that are
said alike, as the second value."
  (let ((uses (append uses *local*)) (differing '()) (alike '()))
    (loop for (bound type number words) in said
          for rustc = (format nil "error~:[[~A]~;~*~]: ~A" (string= number "E----") number
                              (as-a-program-has-it words))
          for here = (multiple-value-bind (met text) (meets-p uses type bound)
                       (if met "nothing: it is taken" text))
          for known = (find-if (lambda (entry)
                                 (and (string= (first entry) bound) (string= (second entry) type)))
                               *said-differently*)
          do (cond ((and known (string= rustc here)) (push known alike))
                   (known)
                   ((string/= rustc here) (push (list bound type rustc here) differing))))
    (values (nreverse differing) (nreverse alike))))

(defun named-in-p (name type)
  "Is NAME, the name of a type, a word of TYPE as it is written?"
  (flet ((word-char-p (c) (or (alphanumericp c) (char= c #\_))))
    (loop for at = (search name type) then (search name type :start2 (1+ at))
          while at
            thereis (and (or (zerop at) (not (word-char-p (char type (1- at)))))
                         (let ((end (+ at (length name))))
                           (or (= end (length type)) (not (word-char-p (char type end)))))))))

(defun unasked-types (types)
  "The types of the library that the compiler has and that no type of TYPES
is or is made of: nothing here holds what is said of them to rustc. (What an
`async` block is has no name in Rust.)"
  (flet ((last-name (name)
           (let ((at (search "::" name :from-end t)))
             (if at (subseq name (+ at 2)) name))))
    (loop for name in (remove "AsyncBlock"
                              (append (mapcar #'cdr clrust::*opaque-types*)
                                      (mapcar #'second clrust::*std-generics*))
                              :test #'string=)
          unless (if (find #\< name)
                     (member name types :test #'string=)
                     (some (lambda (type) (named-in-p (last-name name) type)) types))
            collect name)))

;;; ------------------------------------------------------------------
;;; What is implemented is carried out
;;;
;;; A pair that holds is an impl that a program may use. For the traits that
;;; are used by writing something that the compiler has to make code for, a
;;; function that does so is compiled for every pair that holds:
;;;
;;;     fn used(x: u8) -> Knots { x.into() }
;;;
;;; for `Knots: From<u8>`. An impl that is declared in the library and that
;;; nothing carries out is refused in clrust's own words, and is listed here.

(defparameter *uses-of-a-bound*
  '(("From" "fn used(x: {A}) -> {T} { x.into() }")
    ("Into" "fn used(x: {T}) -> {A} { x.into() }")
    ("TryFrom" "fn used(x: {A}) -> bool { let tried: Result<{T}, _> = x.try_into(); tried.is_ok() }"
     "fn used(x: {A}) -> Result<{T}, {E}> { x.try_into() }")
    ("TryInto" "fn used(x: {T}) -> bool { let tried: Result<{A}, _> = x.try_into(); tried.is_ok() }"
     "fn used(x: {T}) -> Result<{A}, {E}> { x.try_into() }")
    ("FromStr" "fn used(text: &str) -> bool { text.parse::<{T}>().is_ok() }"
     "fn used(text: &str) -> Result<{T}, {E}> { text.parse() }")
    ("AsRef" "fn used<'a>(x: &'a {T}) -> &'a {A} { x.as_ref() }")
    ("AsMut" "fn used<'a>(x: &'a mut {T}) -> &'a mut {A} { x.as_mut() }")
    ("Borrow" "fn used<'a>(x: &'a {T}) -> &'a {A} { x.borrow() }")
    ("BorrowMut" "fn used<'a>(x: &'a mut {T}) -> &'a mut {A} { x.borrow_mut() }")
    ("Deref" "fn used(x: &{T}) { let _ = &**x; }" "fn used<'a>(x: &'a {T}) -> &'a {E} { &**x }")
    ("DerefMut" "fn used(x: &mut {T}) { let _ = &mut **x; }")
    ("Any" "fn used(x: &'static {T}) -> &'static dyn Any { x }")
    ("Sum" "fn used(items: Vec<{A}>) -> {T} { items.into_iter().sum() }")
    ("Product" "fn used(items: Vec<{A}>) -> {T} { items.into_iter().product() }")
    ("Extend" "fn used(x: &mut {T}, items: Vec<{A}>) { x.extend(items); }")
    ("FromIterator" "fn used(items: Vec<{A}>) -> {T} { items.into_iter().collect() }")
    ("ToOwned" "fn used(x: &{T}) { let _ = x.to_owned(); }"
     "fn used(x: &{T}) -> {E} { x.to_owned() }")
    ("ToString" "fn used(x: &{T}) -> String { x.to_string() }")
    ("Display" "fn used(x: &{T}) -> String { format!(\"{}\", x) }")
    ("Debug" "fn used(x: &{T}) -> String { format!(\"{:?}\", x) }")
    ("Clone" "fn used(x: &{T}) { let _: {T} = x.clone(); }")
    ("Copy" "fn used(x: {T}) { let a = x; let b = x; }")
    ("Default" "fn used() { let _: {T} = Default::default(); }")
    ("PartialEq" "fn used(a: &{T}, b: &{A}) -> bool { *a == *b }")
    ("PartialOrd" "fn used(a: &{T}, b: &{A}) -> bool { *a < *b }")
    ("Ord" "fn used(a: &{T}, b: &{T}) -> Ordering { a.cmp(b) }")
    ("Hash" "fn used(x: &{T}) { let mut seen = HashSet::new(); seen.insert(x); }")
    ("Error" "fn used<'a>(x: &'a {T}) -> &'a dyn Error { x }")
    ("Read" "fn used(x: &mut {T}, into: &mut [u8]) -> io::Result<usize> { x.read(into) }")
    ("BufRead" "fn used(x: &mut {T}, line: &mut String) -> io::Result<usize> { x.read_line(line) }")
    ("Write" "fn used(x: &mut {T}, bytes: &[u8]) -> io::Result<usize> { x.write(bytes) }")
    ("Add" "fn used(a: {T}, b: {A}) { let _ = a + b; }" "fn used(a: {T}, b: {A}) -> {E} { a + b }")
    ("Sub" "fn used(a: {T}, b: {A}) { let _ = a - b; }" "fn used(a: {T}, b: {A}) -> {E} { a - b }")
    ("Mul" "fn used(a: {T}, b: {A}) { let _ = a * b; }" "fn used(a: {T}, b: {A}) -> {E} { a * b }")
    ("Div" "fn used(a: {T}, b: {A}) { let _ = a / b; }" "fn used(a: {T}, b: {A}) -> {E} { a / b }")
    ("Rem" "fn used(a: {T}, b: {A}) { let _ = a % b; }" "fn used(a: {T}, b: {A}) -> {E} { a % b }")
    ("BitAnd" "fn used(a: {T}, b: {A}) { let _ = a & b; }" "fn used(a: {T}, b: {A}) -> {E} { a & b }")
    ("BitOr" "fn used(a: {T}, b: {A}) { let _ = a | b; }" "fn used(a: {T}, b: {A}) -> {E} { a | b }")
    ("BitXor" "fn used(a: {T}, b: {A}) { let _ = a ^ b; }" "fn used(a: {T}, b: {A}) -> {E} { a ^ b }")
    ("Shl" "fn used(a: {T}, b: {A}) { let _ = a << b; }" "fn used(a: {T}, b: {A}) -> {E} { a << b }")
    ("Shr" "fn used(a: {T}, b: {A}) { let _ = a >> b; }" "fn used(a: {T}, b: {A}) -> {E} { a >> b }")
    ("Neg" "fn used(a: {T}) { let _ = -a; }" "fn used(a: {T}) -> {E} { -a }")
    ("Not" "fn used(a: {T}) { let _ = !a; }" "fn used(a: {T}) -> {E} { !a }")
    ("AddAssign" "fn used(a: &mut {T}, b: {A}) { *a += b; }")
    ("SubAssign" "fn used(a: &mut {T}, b: {A}) { *a -= b; }")
    ("MulAssign" "fn used(a: &mut {T}, b: {A}) { *a *= b; }")
    ("DivAssign" "fn used(a: &mut {T}, b: {A}) { *a /= b; }")
    ("RemAssign" "fn used(a: &mut {T}, b: {A}) { *a %= b; }")
    ("BitAndAssign" "fn used(a: &mut {T}, b: {A}) { *a &= b; }")
    ("BitOrAssign" "fn used(a: &mut {T}, b: {A}) { *a |= b; }")
    ("BitXorAssign" "fn used(a: &mut {T}, b: {A}) { *a ^= b; }")
    ("ShlAssign" "fn used(a: &mut {T}, b: {A}) { *a <<= b; }")
    ("ShrAssign" "fn used(a: &mut {T}, b: {A}) { *a >>= b; }")
    ("Index" "fn used(a: &{T}, i: {A}) { let _ = &a[i]; }"
     "fn used<'a>(a: &'a {T}, i: {A}) -> &'a {E} { &a[i] }")
    ("IndexMut" "fn used(a: &mut {T}, i: {A}) { let _ = &mut a[i]; }")
    ("SliceIndex" "fn used(row: &{A}, i: {T}) { let _ = &row[i]; }"
     "fn used<'a>(row: &'a {A}, i: {T}) -> &'a {E} { &row[i] }"))
  "For a trait that is used by writing something: the function that uses the
impl of a type {T} for it, where {A} is the trait's type argument. The second
is for a bound that says what an associated type is, which {E} then is.")

(defparameter *not-carried-out*
  '(("From<i32>" "LazyCell<i32>" "a lazy cell is made with what will make its value, and not From the value")
    ("From<i32>" "LazyLock<i32>" "the same")
    ("TryFrom<&'static [u8]>" "&[u8; 4]"
     "a slice is tried as an array by copying it: there is no array that is a part of another row")
    ("DerefMut" "LazyCell<i32>" "what a lazy cell has made is read through it, and not written")
    ("DerefMut" "LazyLock<i32>" "the same")
    ("Extend<()>" "()" "nothing is put into nothing: `extend` is not there for `()`")
    ("Extend<(char, u8)>" "(String, Vec<u8>)"
     "a pair of collections is not extended by pairs: `unzip` is there for making one")
    ("FromIterator<(char, u8)>" "(String, Vec<u8>)" "nor collected into: `unzip` makes one"))
  "The pairs that hold and that the compiler makes no code for, and why: each
(bound type reason). docs/known-gaps.md says the same. One that is carried
out after all fails the check, so that the list holds nothing that is no
longer so.")

(defun bound-parts (bound)
  "BOUND as it is written => the trait's name, its type arguments, and the
type that it says an associated type is, if it says one."
  (let ((open (position #\< bound)))
    (if (null open)
        (values bound nil nil)
        (let ((inside (subseq bound (1+ open) (1- (length bound))))
              (parts '()) (depth 0) (start 0))
          (loop for c across inside
                for i from 0
                do (case c
                     ((#\< #\( #\[) (incf depth))
                     ((#\> #\) #\]) (decf depth))
                     (#\, (when (zerop depth)
                            (push (string-trim " " (subseq inside start i)) parts)
                            (setf start (1+ i))))))
          (push (string-trim " " (subseq inside start)) parts)
          (setf parts (nreverse parts))
          (let ((says (find-if (lambda (part) (search " = " part)) parts)))
            (values (subseq bound 0 open)
                    (remove says parts)
                    (and says (subseq says (+ (search " = " says) 3)))))))))

(defparameter *written-indexes*
  '(("RangeFull" . "..") ("RangeFrom<usize>" . "1..") ("RangeTo<usize>" . "..2")
    ("RangeToInclusive<usize>" . "..=2"))
  "A range that has not both its ends is no value here (docs/known-gaps.md):
it is an index where it is written between the brackets, and that is how the
use of one is written.")

(defun unsized-written-p (type)
  "Is TYPE, as it is written, one that no variable holds: a str, a slice, a
`dyn` type, a Path, an OsStr or a CStr by itself?"
  (or (member type '("str" "Path" "OsStr" "CStr") :test #'string=)
      (eql 0 (search "dyn " type))
      (and (char= (char type 0) #\[) (not (find #\; type)))))

(defun use-of (bound type)
  "The function that uses the impl of BOUND for TYPE, as text; NIL where the
trait is one that nothing is written for."
  (multiple-value-bind (name args says) (bound-parts bound)
    (let ((uses (cdr (assoc name *uses-of-a-bound* :test #'string=))))
      ;; (what has no size is no `dyn Any`: there is nothing to write for it)
      (when (and uses (not (and (string= name "Any") (unsized-written-p type))))
        (let* ((text (if says (second uses) (first uses)))
               (index (cond ((member name '("Index" "IndexMut") :test #'string=) (first args))
                            ((string= name "SliceIndex") type)))
               (written (cdr (assoc index *written-indexes* :test #'equal))))
          (when written
            (setf text (replace-all (replace-all (replace-all text ", i: {A}" "") ", i: {T}" "")
                                    "[i]" (format nil "[~A]" written))))
          (setf text (replace-all text "{T}" type))
          ;; (the argument that is not written is the type itself: `Add` is `Add<Self>`)
          (setf text (replace-all text "{A}" (if args (first args) type)))
          (when says (setf text (replace-all text "{E}" says)))
          text)))))

(defun carried-out-p (uses bound type)
  "Is the function that uses the impl of BOUND for TYPE compiled? The second
value is the first line of what the compiler said, where it is not."
  (let ((source (format nil "~{~A~%~}~A~%fn main() {}~%" (append uses *local*) (use-of bound type))))
    (handler-case
        (handler-bind ((warning #'muffle-warning))
          (clrust::compiled-forms source :package :clrust-impls-test)
          (values t nil))
      (error (e)
        (let ((text (princ-to-string e)))
          (values nil (subseq text 0 (position #\Newline text))))))))

(defun run-carried-out (uses bounds)
  "Compile a use of every pair that holds, of the traits of *USES-OF-A-BOUND*.
=> true if every one is compiled but those of *NOT-CARRIED-OUT*, and none of
those is."
  (let ((used 0) (known 0) (wrong '())
        (limit (if (equal (sb-ext:posix-getenv "CLRUST_IMPLS") "all") nil 40)))
    (loop for (bound . meeting) in bounds
          when (use-of bound "T")
            do (dolist (type meeting)
                 (let ((listed (find-if (lambda (entry)
                                          (and (string= (first entry) bound)
                                               (string= (second entry) type)))
                                        *not-carried-out*))
                       ;; (what the table itself answers otherwise than rustc is
                       ;; the business of the first part)
                       (differs (find-if (lambda (entry)
                                           (and (string= (first entry) bound)
                                                (string= (second entry) type)))
                                         *known-differences*)))
                   ;; (and there is a pair that nothing is written for: see USE-OF)
                   (unless (or differs (null (use-of bound type)))
                     (incf used)
                     (multiple-value-bind (done said) (carried-out-p uses bound type)
                       (cond ((and listed done) (push (list type bound :listed) wrong))
                             (listed (incf known))
                             ((not done) (push (list type bound said) wrong))))))))
    (setf wrong (nreverse wrong))
    (cond ((null wrong)
           (format t "ok   carried out (~:D impls of ~D traits that a program uses by writing something: ~
                      the compiler makes the code of each, but for ~D that are listed)~%"
                   used (length *uses-of-a-bound*) known)
           t)
          (t
           (format t "FAIL carried out (~:D of ~:D impls)~%" (length wrong) used)
           (loop for (type bound said) in wrong
                 for n from 0
                 while (or (null limit) (< n limit))
                 do (if (eq said :listed)
                        (format t "  `~A: ~A` is carried out: take the pair out of *not-carried-out*~%"
                                type bound)
                        (format t "  `~A: ~A` holds, and its use is not compiled: ~A~%    ~A~%"
                                type bound said (use-of bound type))))
           (when (and limit (> (length wrong) limit))
             (format t "  ... and ~:D more: CLRUST_IMPLS=all prints them~%" (- (length wrong) limit)))
           nil))))

;;; ------------------------------------------------------------------
;;; What is not Copy is moved
;;;
;;; Whether a value is still there after it has been handed over is the move
;;; checker's to say, and it has a way of its own to tell (COPY-TYPE-P) that
;;; the generated code goes by as well. The use of `Copy` above holds it to
;;; the table where a type is Copy. Here it is held where a type is not:
;;;
;;;     fn used(x: String) { let a = x; let b = x; }
;;;
;;; has to be refused, with rustc's E0382.

(defparameter *not-moved*
  '(("&mut i32" "a `&mut` is lent again wherever it is handed over, as it is where rustc reborrows it: `let a = x; let b = x;` is the one place where that is not so")
    ("&mut Vec<u8>" "the same")
    ("&mut [u8]" "the same") ("&mut Ready<u8>" "the same"))
  "The types that are not Copy and that the move checker lets be used again
all the same, and why: each (type reason). docs/known-gaps.md says the same.
One that is moved after all fails the check.")

(defun run-moved (uses types bounds)
  "=> true if a value of each type that is not Copy is gone once it has been
handed over, but for the types of *NOT-MOVED*, and none of those is."
  (let ((copy (cdr (assoc "Copy" bounds :test #'string=)))
        (asked 0) (known 0) (wrong '()))
    (dolist (type types)
      (unless (or (member type copy :test #'string=) (unsized-written-p type)
                  ;; (a `&mut` is lent on where the type of what takes it is written)
                  (eql 0 (search "&'static mut " type)))
        (incf asked)
        (let ((listed (find type *not-moved* :key #'first :test #'string=)))
          (multiple-value-bind (taken said)
              (carried-out-p uses "Copy" type)
            (let ((moved (and (not taken) (eql 0 (search "error[E0382]" said)))))
              (cond ((and listed moved) (push (list type :listed) wrong))
                    (listed (incf known))
                    ((not moved) (push (list type (if taken "nothing: it is taken" said)) wrong))))))))
    (setf wrong (nreverse wrong))
    (cond ((null wrong)
           (format t "ok   moved (~:D types that are not Copy: a value of each is gone once it has ~
                      been handed over, but for ~D that are listed)~%"
                   asked known)
           t)
          (t
           (format t "FAIL moved (~:D of ~:D types that are not Copy)~%" (length wrong) asked)
           (loop for (type said) in wrong
                 do (if (eq said :listed)
                        (format t "  a `~A` is moved: take it out of *not-moved*~%" type)
                        (format t "  a `~A` is not Copy, and is used again here: ~A~%" type said)))
           nil))))

(defun run-left-behind ()
  "=> true if reading and declaring the library, as the compiler is loaded,
has left behind nothing that no program has a use for: an executable is the
compiler with a program in it, and carries whatever is left. That is the
inference variables of the declarations, where those of the body that is
being checked are kept; the macros that the library's text defines, each with
the tokens of the whole of its file; which call of a macro wrote what, in the library's
own text; the tree of an impl that is no template, from which nothing is
ever made; all that was read in a module of the library's, which the
module keeps name by name; and room in the parser's tables for three
readings of that text."
  (let ((wrong '()))
    ;; (what nothing holds any longer is not counted as held)
    (sb-ext:gc :full t)
    (flet ((left (count what)
             (unless (zerop count) (push (format nil "~:D ~A" count what) wrong))))
      (left (length clrust::*tvs*)
            "inference variables where those of a body are kept (*tvs*)")
      (left (loop for list in (list clrust::*macro-scope* clrust::*macro-exports*
                                    clrust::*macros-by-glob* clrust::*macros-handed-on*
                                    clrust::*macros-defined* clrust::*macro-items*
                                    clrust::*macros-ahead* clrust::*modules-in-doubt*)
                  sum (length list))
            "macros where those of the program that is being read are kept (CALL-WITH-CRATE-MACROS)")
      (left (hash-table-count clrust::*written-locs*)
            "places that say which call of a macro wrote what is there (*written-locs*)")
      (left (+ (hash-table-count clrust::*attribute-places*)
               (hash-table-count clrust::*attributes-written*))
            "attributes that keep the tokens of the file they are in, for a macro that there is none of")
      (left (loop for trait being the hash-values of (clrust::crate-traits clrust::*std-crate*)
                  sum (count-if (lambda (impl)
                                  (and (null (clrust::timpl-params impl)) (clrust::timpl-item impl)))
                                (clrust::trait-impls trait)))
            "impls that are no templates and keep the tree that they were read as")
      (left (let ((kept 0))
              (labels ((walk (module)
                         (maphash (lambda (key binding)
                                    (declare (ignore key))
                                    (when (and (eq (clrust::binding-kind binding) :module)
                                               (eq (clrust::binding-home binding) module))
                                      (when (getf (cdr (clrust::binding-item binding)) :items)
                                        (incf kept))
                                      (walk (clrust::binding-key binding))))
                                  (clrust::module-items module))))
                (walk (clrust::root-module clrust::*std-crate*)))
              kept)
            "modules of the library's that keep all that was read in them")
      (left (count-if (lambda (name)
                        (let ((table (symbol-value name)))
                          (> (hash-table-size table) (+ 64 (* 2 (hash-table-count table))))))
                      clrust::*node-tables*)
            "tables that are keyed on a node with room for over twice what they hold"))
    (cond ((null wrong)
           (format t "ok   left behind (reading the library leaves nothing in the compiler ~
                      that only the reading needed)~%")
           t)
          (t
           (format t "FAIL left behind (reading the library has left in the compiler, and so ~
                      in every executable:~{ ~A~^;~})~%"
                   (reverse wrong))
           nil))))

(defun run ()
  ;; (asked before anything is compiled here, which would add its own)
  (unless (run-left-behind)
    (sb-ext:exit :code 1))
  (multiple-value-bind (uses types bounds said) (read-expected)
    (when (or (null types) (null bounds))
      (format t "FAIL impls~%  tests/impls.expected names no type or no bound: python3 tests/impls.py writes it~%")
      (sb-ext:exit :code 1))
    (let ((unasked (unasked-types types)))
      (when unasked
        (format t "FAIL impls~%  the compiler has types of the library that tests/impls.py does not ask about:~
                   ~{ ~A~^,~}~%  add them to TYPES there and run it~%"
                unasked)
        (sb-ext:exit :code 1)))
    (let ((pairs 0) (wrong '()) (known 0)
          (worded (multiple-value-bind (differing alike) (differently-said uses said)
                    (append differing
                            (loop for (bound type) in alike
                                  collect (list bound type "the same as here"
                                                "the same: take the pair out of *said-differently*")))))
          (limit (if (equal (sb-ext:posix-getenv "CLRUST_IMPLS") "all") nil 40)))
      (loop for (bound . meeting) in bounds
            do (dolist (type types)
                 (incf pairs)
                 (let ((rustc (and (member type meeting :test #'string=) t))
                       (listed (find-if (lambda (entry)
                                          (and (string= (first entry) bound)
                                               (string= (second entry) type)))
                                        *known-differences*)))
                   (multiple-value-bind (here said) (meets-p uses type bound)
                     (cond ((and listed (eq rustc here))
                            (push (list type bound :listed nil) wrong))
                           (listed (incf known))
                           ((not (eq rustc here))
                            (push (list type bound rustc said) wrong)))))))
      (setf wrong (nreverse wrong))
      (cond ((and (null wrong) (null worded))
             (format t "ok   impls (~:D pairs of ~D types and ~D bounds: the compiler says of each what rustc says, ~
                        but for ~D that are listed, and in rustc's words of ~D)~%"
                     pairs (length types) (length bounds) known
                     (- (length said) (length *said-differently*)))
             (let ((carried (run-carried-out uses bounds))
                   (moved (run-moved uses types bounds)))
               (unless (and carried moved)
                 (sb-ext:exit :code 1))))
            (t
             (format t "FAIL impls (~:D of ~:D pairs differ from rustc, and what is said of ~D of ~D)~%"
                     (length wrong) pairs (length worded) (length said))
             (loop for (bound type rustc here) in worded
                   for n from 0
                   while (or (null limit) (< n limit))
                   do (format t "  `~A: ~A`~%    rustc: ~A~%    here:  ~A~%" type bound rustc here))
             (when (and limit (> (length worded) limit))
               (format t "  ... and ~:D more said differently: CLRUST_IMPLS=all prints them~%"
                       (- (length worded) limit)))
             (loop for (type bound rustc said) in wrong
                   for n from 0
                   while (or (null limit) (< n limit))
                   do (case rustc
                        (:listed (format t "  `~A: ~A` is answered as rustc answers it: take the pair out of ~
                                            *known-differences*~%"
                                         type bound))
                        ((nil) (format t "  `~A: ~A` does not hold, and is taken here~%" type bound))
                        (t (format t "  `~A: ~A` holds, and is refused here: ~A~%" type bound said))))
             (when (and limit (> (length wrong) limit))
               (format t "  ... and ~:D more: CLRUST_IMPLS=all prints them~%" (- (length wrong) limit)))
             ;; by bound, to see where the work is
             (let ((by-bound (make-hash-table :test 'equal)))
               (loop for (nil bound rustc) in wrong
                     unless (eq rustc :listed)
                       do (incf (getf (gethash bound by-bound) (if rustc :refused :taken) 0)))
               (format t "  by bound, refused wrongly / taken wrongly:~%")
               (loop for (bound) in bounds
                     for counts = (gethash bound by-bound)
                     when counts
                       do (format t "    ~A: ~D / ~D~%" bound (getf counts :refused 0) (getf counts :taken 0))))
             (sb-ext:exit :code 1))))))

(run)
