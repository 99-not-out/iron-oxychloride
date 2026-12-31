;;;; builtins-ranges.lisp -- a range that is a value of its own: what a call
;;;; of each of its functions becomes. rt-ranges.lisp does the work.
;;;;
;;;; A range that is gone through where it is written, `(a..b).map(..)`, is an
;;;; iterator and nothing else (see RANGE-ITER), and one that says between the
;;;; brackets which part of a row is meant is no value at all. Anywhere else
;;;; it is a struct, of the one of the library's six types that its ends make
;;;; it: they are written in Rust, with `start` and `end` for fields. What
;;;; such a struct has that an ordinary struct has not is here: its methods,
;;;; that it is an iterator where it has a start, and that it says which part
;;;; of a row, or which keys of a map, are meant.

(in-package :clrust.compiler)

(defparameter *range-types*
  '("Range" "RangeInclusive" "RangeFrom" "RangeTo" "RangeToInclusive" "RangeFull")
  "The structs of the library that a range is, by which of its ends are
written and how.")

(defun range-type-name (ty)
  "Which of the library's range types TY is, by its name, or NIL if it is none."
  (let ((ty (and ty (prune ty))))
    (and (eq (type-head ty) :adt)
         (find-if (lambda (name)
                    (let ((definition (gethash name *builtin-types*)))
                      (and definition (eq (second ty) (adt-sym definition)))))
                  *range-types*))))

(defun range-type-p (ty)
  "Is TY one of the library's range types?"
  (and (range-type-name ty) t))

(defun range-kind (ty)
  "How TY is gone through, if it is one of the library's ranges that can be:
:RANGE for a `Range<T>`, :INCLUSIVE for a `RangeInclusive<T>` and :FROM for a
`RangeFrom<T>`; T is the second value. NIL for any other type, and for none."
  (let ((kind (cdr (assoc (range-type-name ty)
                          '(("Range" . :range) ("RangeInclusive" . :inclusive)
                            ("RangeFrom" . :from))
                          :test #'equal))))
    (and kind (values kind (prune (third (prune ty)))))))

(defun written-range-name (lo hi inclusive)
  "The name of the struct that a range is that is written with the ends LO and
HI, either of which may be missing."
  (cond ((and lo hi) (if inclusive "RangeInclusive" "Range"))
        (lo "RangeFrom")
        (hi (if inclusive "RangeToInclusive" "RangeTo"))
        (t "RangeFull")))

(defun written-range-value-type (node)
  "Where NODE is a range that is written, `a..b`: the type of the struct that
it is as a value, for whatever its ends turn out to be. NIL for any other
expression."
  (when (eq (car node) :range)
    (destructuring-bind (lo hi inclusive) (cdr node)
      (let ((definition (gethash (written-range-name lo hi inclusive) *builtin-types*)))
        (and definition
             (list* :adt (adt-sym definition) (and (or lo hi) (list (fresh)))))))))

(defun note-range-struct (ty)
  "See that the struct that TY is, a range of the library's, has been made by
the time code is generated for what is done with it."
  (if (concrete-type-p ty) (adt-of ty) (defer (adt-of ty))))

(defun range-accessors (ty)
  "The names of the functions that read the fields of the struct that TY is:
its start, its end and, for a RangeInclusive, whether it is exhausted."
  (mapcar #'field-accessor (adt-fields (adt-of ty))))

(defun range-ends (ty)
  "What reads the ends of a range of the type TY, whichever of the six it is:
the names of the functions for its start and its end, either of them NIL for
an end that such a range has not. The third is NIL where the end is not in the
range; where it is, T, or the name of the function that says that it is not
any longer, the last having been taken."
  (let ((fields (adt-fields (adt-of ty))))
    (flet ((reader (name)
             (let ((field (find name fields :key #'field-name :test #'string=)))
               (and field (field-accessor field)))))
      (list (reader "start") (reader "end")
            (or (reader "exhausted") (string= (range-type-name ty) "RangeToInclusive"))))))

(defun quoted-range-ends (ty)
  "RANGE-ENDS of TY, as the arguments of a call."
  (mapcar (lambda (end) (if (member end '(nil t)) end `',end)) (range-ends ty)))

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

(defun number-limits (item)
  "The greatest value of the type ITEM, and what comes after it where a range
without an end is counted through: the least, or NIL for a panic, which is
what a debug build does. See NUMBER-AFTER."
  (destructuring-bind (low high) (range-limits item)
    (list high (and (not *overflow-checks*) (not (eq (prune item) :char)) low))))

(defun range-iter-form (form ty &optional folding)
  "FORM is a range of the type TY, or a `&mut` to one: the iterator that it
is. FOLDING: for a method that Rust makes from `try_fold`."
  (multiple-value-bind (kind item) (range-kind ty)
    (let ((chars (eq item :char)))
      (ecase kind
        (:from `(range-value-from-iter ,form ',(first (range-accessors ty))
                                       ,@(number-limits item) ,chars))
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
  (if (range-type-p ty)
      `(range-value-bounds ,form ,@(quoted-range-ends ty))
      `(index-bounds ,(key-bounds-form form ty))))

(defun sliced-by-range-form (object form ty text)
  "`row[range]`: OBJECT is a row, or text where TEXT, and FORM a range of
indices of the type TY. TEXT is :IN-PLACE for text that is taken to be changed."
  (let ((text (if (eq text :in-place) :in-place (and text t))))
    (if (range-type-p ty)
        `(slice-by-range ,object ,form ,text ,@(quoted-range-ends ty))
        `(slice-by-bounds ,object ,(range-bounds-form form ty) ,text))))

(defun part-by-range-form (object form ty &optional text)
  "`row.get(range)`, as SLICED-BY-RANGE-FORM has `row[range]`: an Option."
  (if (range-type-p ty)
      `(part-by-range ,object ,form ,text ,@(quoted-range-ends ty))
      `(part-by-bounds ,object ,(range-bounds-form form ty) ,text)))

;;; Whatever has a start and an end: `RangeBounds`. The library has it for its
;;; six ranges and for a pair of `Bound`s, `(Excluded(3), Unbounded)`.

(defun bound-item (ty)
  "The T of a `Bound<T>` of the library's, or NIL of any other type."
  (let ((ty (prune ty)) (definition (gethash "Bound" *builtin-types*)))
    (and definition (eq (type-head ty) :adt) (eq (second ty) (adt-sym definition))
         (prune (third ty)))))

(defun bounds-item (ty)
  "What TY has bounds of, if it is one that `RangeBounds` is there for: one of
the ranges, a pair of bounds, or a type parameter that is promised it. T for a
`..`, which is of anything. NIL of any other type."
  (let* ((ty (prune ty)) (name (range-type-name ty)))
    (cond ((equal name "RangeFull") t)
          (name (prune (third ty)))
          ((and (eq (type-head ty) :tuple) (= (length ty) 3))
           (and (bound-item (second ty)) (bound-item (third ty))))
          ((type-has-params-p ty)
           (let ((promised (first (promised-impls (std-trait "RangeBounds") ty))))
             (and promised (prune (first (timpl-args promised)))))))))

(defun bound-parts (ty)
  "Of TY, a `Bound<T>`: a list for `Included` and one for `Excluded`, each what
such a value is in Lisp, what reads what it holds and what makes one; and what
an `Unbounded` is."
  (let ((variants (adt-variants (adt-of ty))))
    (flet ((variant (name) (find name variants :key #'variant-name :test #'string=)))
      (append (loop for name in '("Included" "Excluded")
                    for variant = (variant name)
                    collect (list (variant-sym variant)
                                  (field-accessor (first (variant-fields variant)))
                                  (variant-ctor variant)))
              (list (variant-keyword (variant "Unbounded")))))))

(defun key-bounds-form (form ty)
  "FORM is something with bounds, of the type TY: those, as the methods of a
map take the keys that they are between. See SORTED-BOUNDS."
  (if (range-type-p ty)
      `(range-value-keys ,form ,@(quoted-range-ends ty))
      (flet ((reading (bound type included excluded)
               ;; (whether there is one, and of which kind; and what it is)
               (destructuring-bind ((in read-in make-in) (out read-out make-out) none)
                   (bound-parts type)
                 (declare (ignore make-in make-out none))
                 (list `(typecase ,bound (,in ,included) (,out ,excluded))
                       `(typecase ,bound (,in (,read-in ,bound)) (,out (,read-out ,bound)))))))
        `(let* ((pair ,form) (low (svref pair 0)) (high (svref pair 1)))
           (list ,@(reading 'low (second (prune ty)) t :after)
                 ,@(reading 'high (third (prune ty)) t t)
                 ,(first (reading 'high (third (prune ty)) t nil)))))))

(defun bound-lent-form (form ty of last)
  "The bound that FORM, of the type TY, starts at, or where LAST ends at, as a
`Bound<&OF>`."
  (destructuring-bind ((in read-in included) (out read-out excluded) none)
      (bound-parts (list :adt (adt-sym (gethash "Bound" *builtin-types*)) (list :ref nil of)))
    (declare (ignore in read-in out read-out))
    (if (range-type-p ty)
        (destructuring-bind (start end inclusive) (range-ends ty)
          (let ((reader (if last end start)))
            (cond ((null reader) `(progn ,form ,none))
                  ((or (not last) (eq inclusive t)) `(,included (,reader ,form)))
                  ((null inclusive) `(,excluded (,reader ,form)))
                  (t `(let ((range ,form))
                        (if (,inclusive range)
                            (,excluded (,reader range))
                            (,included (,reader range))))))))
        (destructuring-bind ((in read-in make-in) (out read-out make-out) nothing)
            (bound-parts (if last (third (prune ty)) (second (prune ty))))
          (declare (ignore make-in make-out nothing))
          `(let ((side (svref ,form ,(if last 1 0))))
             (typecase side
               (,in (,included (,read-in side)))
               (,out (,excluded (,read-out side)))
               (t ,none)))))))

(defun within-bounds-form (form x ty of asked)
  "Is X, of the type ASKED, between the bounds of FORM, of the type TY, which
are of the type OF?"
  (flet ((above (low x op) (compare-values op low x of asked))
         (below (x high op) (compare-values op x high asked of)))
    (if (range-type-p ty)
        (destructuring-bind (start end inclusive) (range-ends ty)
          `(let ((range ,form) (x ,x))
             (declare (ignorable range x))
             (and ,@(when start (list (above `(,start range) 'x :le)))
                  ,@(when end
                      (list (cond ((null inclusive) (below 'x `(,end range) :lt))
                                  ((eq inclusive t) (below 'x `(,end range) :le))
                                  (t `(if (,inclusive range)
                                          ,(below 'x `(,end range) :lt)
                                          ,(below 'x `(,end range) :le))))))
                  t)))
        (destructuring-bind ((low-in read-low-in m1) (low-out read-low-out m2) n1)
            (bound-parts (second (prune ty)))
          (declare (ignore m1 m2 n1))
          (destructuring-bind ((high-in read-high-in m3) (high-out read-high-out m4) n2)
              (bound-parts (third (prune ty)))
            (declare (ignore m3 m4 n2))
            `(let* ((pair ,form) (low (svref pair 0)) (high (svref pair 1)) (x ,x))
               (and (typecase low
                      (,low-in ,(above `(,read-low-in low) 'x :le))
                      (,low-out ,(above `(,read-low-out low) 'x :lt))
                      (t t))
                    (typecase high
                      (,high-in ,(below 'x `(,read-high-in high) :le))
                      (,high-out ,(below 'x `(,read-high-out high) :lt))
                      (t t)))))))))

(defun held-to-bounds (ty)
  "TY is what a method of `RangeBounds` is called on: one that the library has
the trait for."
  (unless (or (range-type-p ty) (bounds-item ty))
    (not-carried-out (format nil "`RangeBounds` of a `~A`" (type-string ty)))))

(defemit "std::ops::RangeBounds::start_bound" ((range "Self") (of "T")) (form)
  (held-to-bounds range)
  (bound-lent-form form range of nil))
(defemit "std::ops::RangeBounds::end_bound" ((range "Self") (of "T")) (form)
  (held-to-bounds range)
  (bound-lent-form form range of t))
(defemit "std::ops::RangeBounds::contains" ((range "Self") (of "T") (asked "U")) (form x)
  (held-to-bounds range)
  (within-bounds-form form x range of asked))

(defparameter *iterator-methods-that-fold*
  '("find" "find_map" "position" "rposition" "rfind" "any" "all")
  "The methods of an iterator that Rust makes from `try_fold`: see rt-ranges.lisp.")

;;; What they have of their own is declared in src/library/std/ops.rs. Here is
;;; what a call of one becomes.

(defemit ("std::ops::Range::contains" "std::ops::RangeInclusive::contains"
          "std::ops::RangeFrom::contains" "std::ops::RangeTo::contains"
          "std::ops::RangeToInclusive::contains")
    ((range "Self") (each "T") (asked "U")) (form x)
  (within-bounds-form form x range each asked))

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
