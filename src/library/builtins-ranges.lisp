;;;; builtins-ranges.lisp -- a range that is a value of its own: what can be
;;;; done with one, for the checker and for codegen. rt-ranges.lisp does it.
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

(defun flattened-form (it each)
  "IT is an iterator, and EACH the type of what it gives: the iterator of
what those hold, one after another. A range among them is gone through."
  (if (range-kind each)
      (let ((range (gensym "RANGE")))
        `(iter-flatten (iter-map ,it (lambda (,range) ,(range-iter-form range each)))))
      `(iter-flatten ,it)))

(defun range-bounds-form (form ty)
  "FORM is a range of indices, of the type TY: its bounds as a method that
takes a range is given them. See SLICE-RANGE."
  `(range-value-bounds ,form ,@(mapcar (lambda (accessor) `',accessor) (range-accessors ty))))

(defun sliced-by-range-form (object form ty text)
  "`row[range]`: OBJECT is a row, or text where TEXT, and FORM a range of
indices of the type TY. TEXT is :IN-PLACE for text that is taken to be changed."
  `(slice-by-range ,object ,form ,(if (eq text :in-place) :in-place (and text t))
                   ,@(mapcar (lambda (accessor) `',accessor) (range-accessors ty))))

(defparameter *iterator-methods-by-reference*
  '("next" "next_back" "nth" "nth_back" "by_ref" "find" "find_map" "position" "rposition"
    "rfind" "any" "all")
  "The methods of an iterator that take it as `&mut self`: it is still there
afterwards, less what they took from it.")

(defparameter *iterator-methods-that-fold*
  '("find" "find_map" "position" "rposition" "rfind" "any" "all")
  "Those of them that Rust makes from `try_fold`: see rt-ranges.lisp.")

(defparameter *not-an-iterator-method*
  '("clone" "clone_from" "hash" "to_owned" "borrow" "borrow_mut" "as_ref" "as_mut" "into"
    "try_into" "fmt" "to_string")
  "What a range is asked as the struct it is, though an iterator has a method
of the name too. `eq`, `lt`, `cmp` and their kin are not among them: a range
that is an iterator is asked those as one, by value, which is where rustc
finds them first. (`==` is another matter, and so is a range of floats.)")

(defun range-method (ty name targs expected)
  "The method NAME of a `Range<T>` or a `RangeInclusive<T>`, TY: its own, or
the one that it has as an iterator."
  (multiple-value-bind (kind item) (range-kind ty)
    (when kind
      (note-range-struct ty)
      (let ((item-ref (list :ref nil item))
            (inclusive (eq kind :inclusive)))
        (flet ((field (n) (nth n (range-accessors ty)))
               (compared (op a b) (compare-values op a b item)))
          (or (string-case name
                ("contains"
                 (builtin :ref (list item-ref) :bool (range x)
                   `(let ((range ,range) (x ,x))
                      (and ,(compared :le `(,(field 0) range) 'x)
                           ,(if inclusive
                                `(if (,(field 2) range)
                                     ,(compared :lt 'x `(,(field 1) range))
                                     ,(compared :le 'x `(,(field 1) range)))
                                (compared :lt 'x `(,(field 1) range)))))))
                ("is_empty"
                 (builtin :ref nil :bool (range)
                   `(let ((range ,range))
                      ,(if inclusive
                           `(or (,(field 2) range)
                                (not ,(compared :le `(,(field 0) range) `(,(field 1) range))))
                           `(not ,(compared :lt `(,(field 0) range) `(,(field 1) range)))))))
                (("start" "end")
                 (and inclusive
                      (builtin :ref nil item-ref (range)
                        `(,(field (if (string= name "start") 0 1)) ,range))))
                ("into_inner"
                 (and inclusive
                      (builtin :value nil (list :tuple item item) (range)
                        `(let ((range ,range)) (vector (,(field 0) range) (,(field 1) range))))))
                (("nth" "nth_back")
                 (and inclusive (stepped-type-p item)
                      (builtin :mut (list :usize) (list :option item) (range n)
                        `(range-inclusive-nth ,range ,@(mapcar (lambda (a) `',a) (range-accessors ty))
                                              ,@(range-limits item) ,(eq (prune item) :char) ,n
                                              ,@(when (string= name "nth_back") '(t)))))))
              ;; map, rev, sum and the rest: the range is the iterator
              (and (stepped-type-p item)
                   (not (member name *not-an-iterator-method* :test #'string=))
                   (let ((bm (iter-method (list :iter item) name targs expected)))
                     (and bm
                          (make-bm (if (member name *iterator-methods-by-reference* :test #'string=)
                                       :mut
                                       (bm-self bm))
                                   (bm-params bm) (bm-ret bm)
                                   (let ((folding (and (member name *iterator-methods-that-fold*
                                                               :test #'string=)
                                                       t)))
                                     (lambda (range &rest args)
                                       (apply (bm-emit bm) (range-iter-form range ty folding) args)))
                                   (bm-keeps bm)))))))))))

(defun range-function (segs)
  "`RangeInclusive::new(a, b)`."
  (when (and (equal (last segs 2) '("RangeInclusive" "new"))
             (gethash "RangeInclusive" *builtin-types*))
    (let* ((definition (gethash "RangeInclusive" *builtin-types*))
           (item (fresh))
           (ty (list :adt (adt-sym definition) item)))
      (make-bm nil (list item item)
               (lambda (node) (declare (ignore node)) (note-range-struct ty) ty)
               (lambda (start end) `(,(adt-ctor (adt-of ty)) ,start ,end nil))))))
