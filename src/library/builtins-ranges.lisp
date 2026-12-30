;;;; builtins-ranges.lisp -- a range that is a value of its own: what a call
;;;; of each of its functions becomes. rt-ranges.lisp does the work.
;;;;
;;;; A range written out, `a..b`, is an iterator here (see RANGE-ITER), and
;;;; where it says which part of a row is meant it is no value at all. Where
;;;; the type that is wanted is `Range<T>` or `RangeInclusive<T>` it is a
;;;; struct of that type: one of the library's that is written in Rust, with
;;;; `start` and `end` for fields. What such a struct has that an ordinary
;;;; struct has not is here: its methods, that it is an iterator, and that it
;;;; says which part of a row is meant.

(in-package :clrust.compiler)

(defun range-kind (ty)
  "For a `Range<T>` of the library's, :RANGE, and for a `RangeInclusive<T>`,
:INCLUSIVE; T is the second value. NIL for any other type, and for none."
  (let ((ty (and ty (prune ty))))
    (when (eq (type-head ty) :adt)
      (flet ((made-from-p (name)
               (let ((definition (gethash name *builtin-types*)))
                 (and definition (eq (second ty) (adt-sym definition))))))
        (let ((kind (cond ((made-from-p "Range") :range)
                          ((made-from-p "RangeInclusive") :inclusive))))
          (and kind (values kind (prune (third ty)))))))))

(defun written-range-value-type (node)
  "Where NODE is a range that is written with both its ends, `a..b`: the
type of the struct that it is as a value, for whatever its ends turn out to
be. NIL for any other expression."
  (when (and (eq (car node) :range) (second node) (third node))
    (let ((definition (gethash (if (fourth node) "RangeInclusive" "Range") *builtin-types*)))
      (and definition (list :adt (adt-sym definition) (fresh))))))

(defun note-range-struct (ty)
  "See that the struct that TY is, a range of the library's, has been made by
the time code is generated for what is done with it."
  (if (concrete-type-p ty) (adt-of ty) (defer (adt-of ty))))

(defun range-accessors (ty)
  "The names of the functions that read the fields of the struct that TY is:
its start, its end and, for a RangeInclusive, whether it is exhausted."
  (mapcar #'field-accessor (adt-fields (adt-of ty))))

(defun stepped-type-p (ty)
  "Can a range of TY be gone through? One of integers or of characters can."
  (let ((ty (prune ty)))
    (or (integral-type-p ty) (eq ty :char))))

(defun range-limits (item)
  "The least and the greatest value of the type ITEM, as a range counts them."
  (let ((item (prune item)))
    (if (eq item :char)
        (list 0 (char-rank (code-char (1- char-code-limit))))
        (list (int-min item) (int-max item)))))

(defun range-iter-form (form ty &optional folding)
  "FORM is a range of the type TY, or a `&mut` to one: the iterator that it
is. FOLDING: for a method that Rust makes from `try_fold`."
  (multiple-value-bind (kind item) (range-kind ty)
    (let ((chars (eq item :char)))
      (ecase kind
        (:range
         (destructuring-bind (start end) (range-accessors ty)
           `(range-value-iter ,form ',start ',end ,chars)))
        (:inclusive
         (destructuring-bind (start end exhausted) (range-accessors ty)
           `(range-inclusive-iter ,form ',start ',end ',exhausted ,@(range-limits item) ,chars
                                  ,@(when folding '(t)))))))))

(defun range-bounds-form (form ty)
  "FORM is a range of indices, of the type TY: its bounds as a method that
takes a range is given them. See SLICE-RANGE."
  `(range-value-bounds ,form ,@(mapcar (lambda (accessor) `',accessor) (range-accessors ty))))

(defun sliced-by-range-form (object form ty text)
  "`row[range]`: OBJECT is a row, or text where TEXT, and FORM a range of
indices of the type TY. TEXT is :IN-PLACE for text that is taken to be changed."
  `(slice-by-range ,object ,form ,(if (eq text :in-place) :in-place (and text t))
                   ,@(mapcar (lambda (accessor) `',accessor) (range-accessors ty))))

(defparameter *iterator-methods-that-fold*
  '("find" "find_map" "position" "rposition" "rfind" "any" "all")
  "The methods of an iterator that Rust makes from `try_fold`: see rt-ranges.lisp.")

;;; What they have of their own is declared in src/library/std/ops.rs. Here is
;;; what a call of one becomes.

(defemit "std::ops::Range::contains" ((range "Self") (each "T") (asked "U")) (form x)
  (destructuring-bind (start end) (range-accessors range)
    `(let ((range ,form) (x ,x))
       (and ,(compare-values :le `(,start range) 'x each asked)
            ,(compare-values :lt 'x `(,end range) asked each)))))
(defemit "std::ops::RangeInclusive::contains" ((range "Self") (each "T") (asked "U")) (form x)
  (destructuring-bind (start end exhausted) (range-accessors range)
    `(let ((range ,form) (x ,x))
       (and ,(compare-values :le `(,start range) 'x each asked)
            (if (,exhausted range)
                ,(compare-values :lt 'x `(,end range) asked each)
                ,(compare-values :le 'x `(,end range) asked each))))))

(defemit "std::ops::Range::is_empty" ((range "Self") (each "T")) (form)
  (destructuring-bind (start end) (range-accessors range)
    `(let ((range ,form))
       (not ,(compare-values :lt `(,start range) `(,end range) each)))))
(defemit "std::ops::RangeInclusive::is_empty" ((range "Self") (each "T")) (form)
  (destructuring-bind (start end exhausted) (range-accessors range)
    `(let ((range ,form))
       (or (,exhausted range)
           (not ,(compare-values :le `(,start range) `(,end range) each))))))

(defemit "std::ops::RangeInclusive::new" ((range "Self")) (start end)
  `(,(adt-ctor (adt-of range)) ,start ,end nil))
(defemit "std::ops::RangeInclusive::start" ((range "Self")) (form)
  `(,(first (range-accessors range)) ,form))
(defemit "std::ops::RangeInclusive::end" ((range "Self")) (form)
  `(,(second (range-accessors range)) ,form))
(defemit "std::ops::RangeInclusive::into_inner" ((range "Self")) (form)
  (destructuring-bind (start end exhausted) (range-accessors range)
    (declare (ignore exhausted))
    `(let ((range ,form)) (vector (,start range) (,end range)))))

(defun range-method-emitter (ty name emit)
  "What makes the form of a call of NAME, a method that every iterator has, of
a range of the type TY, where EMIT makes it of an iterator: the range is made
one. A RangeInclusive counts on by itself, since where it stops is a value of
its own."
  (multiple-value-bind (kind item) (range-kind ty)
    (if (and (eq kind :inclusive) (member name '("nth" "nth_back") :test #'string=))
        (lambda (range n)
          `(range-inclusive-nth ,range ,@(mapcar (lambda (a) `',a) (range-accessors ty))
                                ,@(range-limits item) ,(eq (prune item) :char) ,n
                                ,@(when (string= name "nth_back") '(t))))
        (let ((folding (and (member name *iterator-methods-that-fold* :test #'string=) t)))
          (lambda (range &rest forms)
            (apply emit (range-iter-form range ty folding) forms))))))
