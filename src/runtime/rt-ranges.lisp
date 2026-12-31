;;;; rt-ranges.lisp -- a range that is a value of its own, at run time.
;;;;
;;;; `Range<T>` and `RangeInclusive<T>` are structs of the library's that are
;;;; written in Rust, in src/library/std/ops.rs: a range has its two ends for
;;;; fields, and the one that has its last has a flag beside them, `exhausted`. Such a range is an iterator as it stands: what is
;;;; taken from it moves an end along in the struct, where the program can
;;;; see it. There is a struct for each T, so the functions here are told the
;;;; names of the functions that read its fields: START, END and EXHAUSTED.
;;;;
;;;; A range is counted through as integers. For a range of characters, CHARS,
;;;; those are what CHAR-RANK makes of its ends.

(in-package :clrust.runtime)

(defun range-end (range accessor chars)
  "The end of RANGE that ACCESSOR reads, as an integer."
  (let ((value (funcall (the symbol accessor) range)))
    (if chars (char-rank value) value)))

(defun (setf range-end) (rank range accessor chars)
  (funcall (fdefinition (list 'setf accessor)) (if chars (rank-char rank) rank) range)
  rank)

(declaim (inline range-item))
(defun range-item (rank chars) (if chars (rank-char rank) rank))

(defun range-value-iter (range start end chars)
  "RANGE, a `Range<T>`, as the iterator that it is: what is taken from the
front moves its start on, and what is taken from the back, its end."
  (flet ((front () (range-end range start chars))
         (past () (range-end range end chars)))
    (make-iter (lambda ()
                 (let ((i (front)))
                   (cond ((< i (past))
                          (setf (range-end range start chars) (1+ i))
                          (range-item i chars))
                         (t '%done))))
               (lambda ()
                 (let ((j (past)))
                   (cond ((< (front) j)
                          (setf (range-end range end chars) (1- j))
                          (range-item (1- j) chars))
                         (t '%done))))
               (lambda () (max 0 (- (past) (front)))))))

;;; The range that has its last cannot say that it is empty by its ends
;;; alone, when its last is the greatest value that T has: so it keeps a flag.
;;; `next` moves the start on by one whatever the end is, round to the least
;;; value after the greatest, and the flag says whether it went round. The
;;; methods that Rust makes from `try_fold`, `find` and `any` among them, go
;;; another way: the start stops at the end, and the flag is set as the last
;;; item is handed out. A program that looks at a range afterwards sees which.

(defun range-inclusive-empty-p (range start end exhausted chars)
  (or (funcall (the symbol exhausted) range)
      (> (range-end range start chars) (range-end range end chars))))

(defun range-inclusive-iter (range start end exhausted low high chars &optional folding)
  "RANGE, a `RangeInclusive<T>`, as the iterator that it is. LOW and HIGH are
the least and the greatest that T has. FOLDING: as `try_fold` goes through it."
  (flet ((empty () (range-inclusive-empty-p range start end exhausted chars))
         (spent (flag) (funcall (fdefinition (list 'setf exhausted)) flag range)))
    (make-iter
     (lambda ()
       (if (empty)
           '%done
           (let ((i (range-end range start chars)))
             (cond ((not folding)
                    (spent (= i high))
                    (setf (range-end range start chars) (if (= i high) low (1+ i))))
                   ((< i (range-end range end chars))
                    (setf (range-end range start chars) (1+ i)))
                   (t (spent t)))
             (range-item i chars))))
     (lambda ()
       (if (empty)
           '%done
           (let ((j (range-end range end chars)))
             (cond ((not folding)
                    (spent (= j low))
                    (setf (range-end range end chars) (if (= j low) high (1- j))))
                   ((< (range-end range start chars) j)
                    (setf (range-end range end chars) (1- j)))
                   (t (spent t)))
             (range-item j chars))))
     (lambda ()
       (if (empty)
           0
           (1+ (- (range-end range end chars) (range-end range start chars))))))))

(defun range-inclusive-nth (range start end exhausted low high chars n &optional back)
  "`nth` of a `RangeInclusive<T>`, and `nth_back` where BACK: the end that it
counts from goes N and one more along, round past the last value that T has
if it comes to that, whether or not the item is in the range."
  (if (range-inclusive-empty-p range start end exhausted chars)
      :none
      (let* ((moving (if back end start))
             (from (range-end range moving chars))
             (raw (if back (- from n) (+ from n)))
             (over (if back (< raw low) (> raw high)))
             (at (+ low (mod (- raw low) (1+ (- high low)))))
             (round-again (= at (if back low high))))
        (setf (range-end range moving chars)
              (cond (round-again (if back high low))
                    (back (1- at))
                    (t (1+ at))))
        (funcall (fdefinition (list 'setf exhausted)) (or over round-again) range)
        (if (and (not over)
                 (if back
                     (>= at (range-end range start chars))
                     (<= at (range-end range end chars))))
            (some (range-item at chars))
            :none))))

(defun range-value-from-iter (range start high low chars)
  "RANGE, a `RangeFrom<T>`, as the iterator that it is: it has no end but that
T has one. HIGH is the greatest that T has, and LOW is as NUMBER-AFTER has it."
  (endless (lambda ()
             (let ((i (range-end range start chars)))
               (when (and chars (= i high)) (panic "overflow in `Step::forward`"))
               (setf (range-end range start chars) (number-after i high low))
               (range-item i chars)))))

;;; Any of the six kinds of range says which part of a row, of text or of a
;;; map's keys is meant. START and END are NIL for an end that it has not;
;;; INCLUSIVE is NIL where the end is not in it, T where it is, and for a
;;; RangeInclusive the name of what reads its flag. One that has given its last
;;; stops short of its end, as the library's `end_bound` has it.

(declaim (inline read-range-end))
(defun read-range-end (range accessor)
  (and accessor (funcall (the symbol accessor) range)))

(defun range-end-included-p (range inclusive)
  (and inclusive
       (or (eq inclusive t) (not (funcall (the symbol inclusive) range)))))

(defun range-value-bounds (range start end inclusive)
  "The indices that RANGE is of, as SLICE-RANGE takes them: what a method
such as `drain` is given."
  (let ((first (read-range-end range start)) (last (read-range-end range end)))
    (if (range-end-included-p range inclusive)
        (list first last)
        (cons first last))))

(defun range-value-keys (range start end inclusive)
  "The keys that RANGE is of, as SORTED-BOUNDS takes them."
  (list (and start t) (read-range-end range start)
        (and end t) (read-range-end range end)
        (range-end-included-p range inclusive)))

(defun index-bounds (keys)
  "KEYS are bounds as SORTED-BOUNDS takes them, and of indices: the same, as
SLICE-RANGE takes them."
  (destructuring-bind (lower-p lower upper-p upper inclusive) keys
    (cons (and lower-p (if (eq lower-p :after) (1+ lower) lower))
          (and upper-p (if inclusive (list upper) upper)))))

(defun slice-by-bounds (object bounds text)
  "The part of OBJECT that BOUNDS are of, which are as SLICE-RANGE takes them.
OBJECT is text where TEXT; :IN-PLACE where the part is taken to be changed:
see STR-SLICE-MUT."
  (let ((cut (cond ((eq text :in-place) #'str-slice-mut) (text #'str-slice) (t #'slice)))
        (end (cdr bounds)))
    (if (consp end)
        (funcall cut object (car bounds) (car end) t)
        (funcall cut object (car bounds) end))))

(defun slice-by-range (object range text start end inclusive)
  "`row[range]`, and `text[range]` where TEXT: the part of OBJECT that RANGE
is of, as SLICE-BY-BOUNDS has it. A RangeInclusive that has given its last is
the nothing after its end, where there is such a place."
  (if (and inclusive (not (range-end-included-p range inclusive)))
      (let ((last (read-range-end range end)))
        (slice-by-bounds object
                         (if (< last (if text (str-len object) (length object)))
                             (cons (1+ last) (1+ last))
                             (list (read-range-end range start) last))
                         text))
      (slice-by-bounds object (range-value-bounds range start end inclusive) text)))

(defun part-by-bounds (object bounds text)
  "`row.get(range)`, and `text.get(range)` where TEXT: the part of OBJECT that
BOUNDS are of, which are as SLICE-RANGE takes them; None where it has none."
  (let* ((len (if text (str-len object) (length object)))
         (first (or (car bounds) 0))
         (end (cdr bounds))
         (past (cond ((null end) len) ((consp end) (1+ (car end))) (t end))))
    (cond ((not (<= first past len)) :none)
          ((not text) (some (slice object first past)))
          ((not (and (char-boundary object first) (char-boundary object past))) :none)
          ((eq text :in-place) (some (str-slice-mut object first past)))
          (t (some (str-slice object first past))))))

(defun part-by-range (object range text start end inclusive)
  "PART-BY-BOUNDS of RANGE's, as SLICE-BY-RANGE has `row[range]`."
  (part-by-bounds object
                  (if (and inclusive (not (range-end-included-p range inclusive)))
                      (let ((past (1+ (read-range-end range end)))) (cons past past))
                      (range-value-bounds range start end inclusive))
                  text))

(defun write-range-debug (value type stream indent)
  "`2..7`, `'a'..='e'`, `2..`; each end that there is as `{:?}` shows it, and
` (exhausted)` after a RangeInclusive whose flag is set."
  (let* ((adt (type-adt type))
         (fields (adt-fields adt)))
    (flet ((field (name) (find name fields :key #'field-name :test #'string=))
           (show (field)
             (when field
               (write-debug (funcall (field-accessor field) value) (field-type field)
                            stream indent))))
      (show (field "start"))
      (write-string (if (search "Inclusive" (adt-name adt)) "..=" "..") stream)
      (show (field "end"))
      (when (and (field "exhausted") (funcall (field-accessor (field "exhausted")) value))
        (write-string " (exhausted)" stream)))))

(defun str-range (s bounds)
  "The characters of S that the bytes BOUNDS are, which are as SLICE-RANGE
takes them: from which one, and up to which."
  (multiple-value-bind (first past) (slice-range bounds (str-len s))
    (values (or (char-boundary s first)
                (panic "assertion failed: self.is_char_boundary(start)"))
            (or (char-boundary s past)
                (panic "assertion failed: self.is_char_boundary(end)")))))

(defun str-drain (s bounds)
  "String::drain: S without the bytes BOUNDS, and an iterator over the chars
that those were."
  (multiple-value-bind (from to) (str-range s bounds)
    (let ((removed (subseq s from to)) (length (length s)))
      (replace s s :start1 from :start2 to)
      (setf (fill-pointer s) (- length (- to from)))
      (vec-iter removed))))

(defun str-extend-within (s bounds)
  "String::extend_from_within: the bytes BOUNDS of S once more, at its end."
  (multiple-value-bind (from to) (str-range s bounds)
    (push-str s (subseq s from to))
    nil))

(defun str-replace-range (s bounds with)
  "String::replace_range: BOUNDS are in bytes, as SLICE-RANGE takes them."
  (multiple-value-bind (first past) (slice-range bounds (str-len s))
    (let* ((i (or (char-boundary s first)
                  (panic "start of range should be a character boundary")))
           (j (or (char-boundary s past)
                  (panic "end of range should be a character boundary")))
           (tail (subseq s j)))
      (setf (fill-pointer s) i)
      (push-str s with)
      (push-str s tail)
      nil)))
