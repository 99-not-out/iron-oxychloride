;;;; What `std::mem::size_of` and its like answer. A value here is a Lisp
;;;; object, laid out as Lisp pleases; what rustc would make of its type is
;;;; worked out from the type alone, for a 64-bit machine, by the rules that
;;;; rustc goes by. Rust promises few of them, but a program can see what they
;;;; come to, and generic code asks: serde, for one, asks for the size of
;;;; whatever a Vec is to hold, to know how much room to make.
;;;;
;;;; A LAYOUT is (size alignment niches where width never): the size and the
;;;; alignment in bytes. NICHES is how many bit patterns no value of the type
;;;; ever has, which is where an enum puts the variants that have nothing in
;;;; them; WHERE and WIDTH are the place and the size of what has those
;;;; patterns. NEVER is true of a type that has no values. What is not worked
;;;; out at all is NIL: a closure and a `fn`, which have one type here; an
;;;; iterator; what the machine's own libraries decide (a Mutex, a File).

(in-package #:clrust.compiler)

(defun unsized-type-p (ty)
  "Is TY a type that is only ever met behind a pointer, which then carries
its length, or its vtable, beside the address?"
  (let ((ty (prune ty)))
    (or (member ty '(:str :c-str :os-str :path))
        (eq (type-head ty) :slice)
        (and (eq (type-head ty) :dyn) (not (third ty))))))

(defun unsized-end (ty)
  "What has no size in TY: itself, or what a struct ends in, the `[u8]` of a
`struct Raw { bytes: [u8] }`. NIL of a type that has a size."
  (let ((ty (prune ty)))
    (if (unsized-type-p ty)
        ty
        (let ((adt (and (eq (type-head ty) :adt) (adt-of ty))))
          (and adt (eq (adt-kind adt) :struct) (adt-fields adt)
               (unsized-end (field-type (car (last (adt-fields adt))))))))))

(defun layout (size align &optional (niches 0) (where 0) (width align) never)
  (list size align niches where width never))

(defun without-niche (layout)
  "That LAYOUT of what may hold anything at all where it is, a Cell or a union."
  (layout (first layout) (second layout) 0 0 0 (sixth layout)))

(defun round-up (n unit) (* unit (ceiling n unit)))

(defun fields-in-order (layouts kind end-first)
  "The fields that have LAYOUTS in the order that rustc puts them in memory: the
most closely aligned first, with what has the most niches at the edge, where the
other variants of an enum leave it alone: at the front, or with END-FIRST at the
back. Of KIND :TAGGED, which come after a tag, the least aligned are first. What
is as large as some greater alignment, `[u8; 4]`, is ranked as if it had that."
  (let* ((widest (reduce #'max layouts :key #'second :initial-value 1))
         (most (reduce #'max layouts :key #'third :initial-value 0)))
    (labels ((power (n) (1- (integer-length (logand n (- n))))) ; (of two, that divides N)
             (rank (layout)
               (destructuring-bind (size align niches &rest more) layout
                 (declare (ignore more))
                 (let ((as-align (power (max align size))))
                   (cond ((zerop most) as-align)
                         ((not end-first) (min (power widest) as-align))
                         ((= niches most) (power align))
                         (t as-align)))))
             (from-edge (layout)
               (destructuring-bind (size align niches where width never) layout
                 (declare (ignore align never))
                 (cond ((zerop niches) 0)
                       (end-first (- where (- size width)))
                       (t where))))
             (key (layout)
               (if (eq kind :tagged)
                   (list (rank layout) (third layout))
                   (list (if (and (zerop (first layout)) (= (second layout) 1)) 0 1)
                         (- (rank layout))
                         (if end-first (third layout) (- (third layout)))
                         (if end-first (- (from-edge layout)) (from-edge layout)))))
             (before-p (a b)
               (loop for x in a for y in b
                     do (cond ((< x y) (return t)) ((> x y) (return nil))))))
      (if (eq kind :tuple)              ; (the last of a tuple stays the last)
          (append (fields-in-order (butlast layouts) nil end-first) (last layouts))
          (stable-sort (copy-list layouts) #'before-p :key #'key)))))

(defun laid-out (layouts end-first tag align)
  "The layout of a struct whose fields have LAYOUTS, in that order, after TAG
bytes that are as many as ALIGN asks for: of all the niches in them one is the struct's."
  (let ((end (round-up tag align)) (niches 0) (where 0) (width 0))
    (dolist (field layouts)
      (setf end (round-up end (second field)))
      (when (and (plusp (third field))
                 (if end-first (>= (third field) niches) (> (third field) niches)))
        (setf niches (third field) where (+ end (fourth field)) width (fifth field)))
      (incf end (first field)))
    (let ((align (reduce #'max layouts :key #'second :initial-value align)))
      (layout (round-up end align) align niches where width (and (some-never-p layouts) t)))))

(defun some-never-p (layouts) (cl:some #'sixth layouts))

(defun struct-layout (layouts in-order &optional kind (tag 0) (align 1))
  "The layout of a struct whose fields have LAYOUTS. IN-ORDER keeps them as they
were declared, which is what #[repr(C)] asks for; else they are put where they waste
least. KIND is :TUPLE of a tuple, and :TAGGED of a variant that has TAG bytes before
it, aligned to ALIGN."
  (flet ((try (end-first)
           (laid-out (if in-order layouts (fields-in-order layouts kind end-first))
                     end-first tag align)))
    (let ((layout (try nil)))
      ;; (a niche that is at neither edge: the other way round may be better)
      (destructuring-bind (size align niches where width never) layout
        (declare (ignore align never))
        (if (and (plusp niches) (cdr layouts) (not in-order) (not (eq kind :tuple))
                 (plusp where) (plusp (- size where width)))
            (let ((other (try t)))
              (if (> where (- (first other) (fourth other) (fifth other))) other layout))
            layout)))))

(defun bytes-for (lo hi)
  "The size of the smallest integer that holds all from LO to HI."
  (find-if (lambda (bytes)
             (let ((bits (* 8 bytes)))
               (or (<= 0 lo hi (1- (ash 1 bits)))
                   (<= (- (ash 1 (1- bits))) lo hi (1- (ash 1 (1- bits)))))))
           '(1 2 4 8 16)))

(defun enum-layout (variants &optional discs repr)
  "The layout of an enum of VARIANTS, each a list of the layouts of its fields.
DISCS are their discriminants, if they are not 0, 1 and so on, and REPR what its
#[repr] says. Either a tag comes before the fields, or the variants that have
little in them go where the largest has a niche: whichever is smaller."
  (let* ((discs (or discs (loop for i from 0 below (length variants) collect i)))
         (named (repr-integer repr)) (like-c (member "C" repr :test #'string=))
         (fixed (or named like-c))
         ;; (what can never be made, and has nothing in it, is not there)
         (there (mapcar (lambda (fields)
                          (not (and (some-never-p fields)
                                    (every (lambda (f) (equal (list (first f) (second f)) '(0 1)))
                                           fields))))
                        variants)))
    (cond ((and (not fixed) (notany #'identity there)) (layout 0 1 0 0 0 t))
          ((and (not fixed) (= 1 (count t there)))
           (struct-layout (nth (position t there) variants) nil))
          (t (let ((tagged (tagged-layout variants there discs named like-c))
                   (niched (and (not fixed) (niched-layout variants there))))
               (if (and niched
                        (or (< (first niched) (first tagged))
                            (and (= (first niched) (first tagged))
                                 (> (third niched) (third tagged)))))
                   niched
                   tagged))))))

(defun niched-layout (variants there)
  "That of an enum whose variants but the largest are told by the patterns that
the largest never has, and have what is in them beside the place of those."
  (let* ((layouts (mapcar (lambda (fields) (struct-layout fields nil)) variants))
         (largest (let ((size (reduce #'max layouts :key #'first)))
                    (position size layouts :key #'first :from-end t)))
         (told (loop for i from 0 for here in there
                     when (and here (/= i largest)) collect i)))
    (destructuring-bind (size align niches where width never) (nth largest layouts)
      (declare (ignore align never))
      ;; (one pattern for each from the first of them to the last)
      (let ((left (- niches (if told (1+ (- (car (last told)) (first told))) 0)))
            (align (reduce #'max layouts :key #'second)))
        (and told (>= left 0)
             (loop for layout in layouts for i from 0
                   always (or (= i largest)
                              (<= (first layout) where)
                              (<= (+ (round-up (+ where width) (second layout)) (first layout)) size)))
             (zerop (mod size align))
             (layout size align left where width (every #'sixth layouts)))))))

(defun tagged-layout (variants there discs named like-c)
  "That of an enum whose variants each have a tag before what is in them."
  (let* ((used (loop for disc in discs for here in there for fields in variants
                     when (and here (not (some-never-p fields))) collect disc))
         (lo (if used (reduce #'min used) 0)) (hi (if used (reduce #'max used) 0))
         (least (cond (named (/ (int-bits named) 8)) (like-c 4) (t (bytes-for lo hi))))
         (first-at (if like-c
                       (reduce #'max (reduce #'append variants) :key #'second :initial-value least)
                       least))
         (layouts (mapcar (lambda (fields)
                            (struct-layout fields (or like-c named) :tagged least first-at))
                          variants))
         (align (reduce #'max layouts :key #'second :initial-value least))
         ;; (the tag fills the room that there is before the first field)
         (room (loop for fields in variants
                     for first = (find-if-not (lambda (f) (equal (list (first f) (second f)) '(0 1)))
                                              (if (or like-c named)
                                                  fields
                                                  (fields-in-order fields :tagged nil)))
                     when first minimize (second first)))
         (tag (if (or named like-c) least (max least (or room least)))))
    (layout (round-up (reduce #'max layouts :key #'first) align) align
            (- (ash 1 (* 8 tag)) (1+ (- hi lo)))
            0 tag (notany #'identity there))))

(defun repr-number (repr word)
  "The number that REPR, the words of a #[repr], gives WORD: the 16 of
`align(16)`, and the 1 that a bare `packed` is. NIL where WORD is not there."
  (let ((there (member word repr :test #'string=)))
    (and there
         (or (and (second there) (parse-integer (second there) :junk-allowed t)) 1))))

(defun packed-layout (layout most)
  "LAYOUT, that of a field of a struct that is packed, where nothing is aligned
to more than MOST."
  (destructuring-bind (size align &rest more) layout
    (list* size (min align most) more)))

(defun aligned-layout (layout least)
  "LAYOUT, of something that is aligned to LEAST at the least."
  (and layout
       (destructuring-bind (size align &rest more) layout
         (let ((align (max align least)))
           (list* (round-up size align) align more)))))

(defun adt-layout (ty)
  (let* ((adt (adt-of ty))
         (repr (and adt (adt-repr adt)))
         (most (repr-number repr "packed"))
         (least (or (repr-number repr "align") 1)))
    (cond ((or (null adt) (adt-view adt)) nil)
          ((cow-inner ty) (enum-of (list :ref nil (cow-inner ty)) (cow-owns ty)))
          ((eq (adt-kind adt) :struct)
           (let ((layouts (layouts-of (mapcar #'field-type (adt-fields adt)))))
             (and (listp layouts)
                  (aligned-layout
                   (struct-layout (if most
                                      (mapcar (lambda (field) (packed-layout field most)) layouts)
                                      layouts)
                                  (member "C" repr :test #'string=))
                   least))))
          (t (let ((variants (mapcar (lambda (variant)
                                       (layouts-of (mapcar #'field-type (variant-fields variant))))
                                     (adt-variants adt))))
               (and (every #'listp variants)
                    (aligned-layout
                     (enum-layout variants (mapcar #'variant-disc (adt-variants adt)) repr)
                     least)))))))

(defun layouts-of (types)
  "The layouts of TYPES; or :UNKNOWN, if one of them is not worked out."
  (let ((layouts (mapcar #'type-layout types)))
    (if (every #'identity layouts) layouts :unknown)))

(defun enum-of (&rest types)
  "The layout of an enum that has a variant for each of TYPES, with one of it in
it; NIL stands for a variant that has nothing."
  (let ((variants (mapcar (lambda (type) (and type (layouts-of (list type)))) types)))
    (and (every #'listp variants) (enum-layout variants))))

(defun struct-of (&rest types)
  (let ((layouts (layouts-of types)))
    (and (listp layouts) (struct-layout layouts nil))))

(defun pointer-layout (to)
  "That of a reference to a TO, or of a Box of one. (A `dyn Fn` and a closure are
one type here, and a `dyn Iterator` and an iterator: of a pointer to either it is
not known which.)"
  (cond ((member (type-head (prune to)) '(:fn :iter)) nil)
        ((unsized-type-p to) (layout 16 8 1 0 8))
        (t (layout 8 8 1))))

(defun type-layout (ty)
  "What rustc makes of the type TY, a layout: see the head of this file."
  (let ((ty (prune ty)))
    (cond ((integral-type-p ty) (let ((n (/ (int-bits (final-int ty)) 8))) (layout n n)))
          ((numeric-type-p ty) (if (eq (final-float ty) :f32) (layout 4 4) (layout 8 8)))
          ((atom ty) (library-layout ty))
          (t (case (car ty)
               (:vec (layout 24 8 (ash 1 63)))
               (:ref (pointer-layout (third ty)))
               (:ptr (let ((pointer (pointer-layout (third ty)))) ; (which may be null)
                       (and pointer (without-niche pointer))))
               (:box (pointer-layout (second ty)))
               (:tuple (let ((layouts (layouts-of (cdr ty))))
                         (and (listp layouts) (struct-layout layouts nil :tuple))))
               (:array (let ((elt (type-layout (second ty))) (n (third ty)))
                         (and elt (integerp n)
                              (destructuring-bind (size align niches where width never) elt
                                (if (plusp n)
                                    (layout (* n size) align niches where width never)
                                    (layout 0 align))))))
               (:option (enum-of nil (second ty)))
               (:result (enum-of (second ty) (third ty)))
               (:adt (adt-layout ty))
               (:std (held-layout ty))
               (t nil))))))

(defun library-layout (ty)
  "That of a type of the library's that has no parameters, a keyword."
  (case ty
    (:bool (layout 1 1 254))
    (:char (layout 4 4 (- (ash 1 32) #x110000)))
    (:unit (layout 0 1))
    (:never (layout 0 1 0 0 0 t))
    ((:string :path-buf :os-string) (layout 24 8 (ash 1 63)))
    (:c-string (layout 16 8 1 0 8))     ; (a Box of the bytes)
    ((:duration :instant :system-time)  ; (seconds, and under 10^9 nanoseconds)
     (layout 16 8 (- (ash 1 32) 1000000000) 8 4))
    (:io-error (layout 8 8 1))
    (:waker (layout 16 8 1))            ; (a pointer, and one to a table of functions)
    (:context (layout 32 8 1))
    ((:random-state :io-slice :io-slice-mut) (layout 16 8))
    (:default-hasher (layout 72 8))
    (t (let ((inner (and (assoc ty *atomic-types*) (atomic-inner ty))))
         (and inner (without-niche (type-layout inner)))))))

(defun held-layout (ty)
  "That of a type of the library's that is made for what it holds, (:STD name …)."
  (flet ((hidden (type) (let ((layout (type-layout type))) (and layout (without-niche layout)))))
    (cond ((or (kept-inner ty) (pin-inner ty)) (type-layout (third ty)))
          ((number-inner ty)            ; (0 is the one pattern that it never is)
           (let ((inner (type-layout (number-inner ty))))
             (and inner (layout (first inner) (second inner) 1 0 (first inner)))))
          ;; (what may be anything has no pattern that it never is)
          ((place-inner ty) (hidden (third ty)))
          (t (case (second ty)
               ((unsafe-cell cell) (hidden (third ty)))
               (atomic-ptr (layout 8 8))
               (once-cell (hidden (list :option (third ty))))
               (ref-cell (let ((held (hidden (third ty)))) ; (beside how it is lent)
                           (and held (struct-layout (list (layout 8 8) held) nil))))
               ((rc arc weak sync-weak) (pointer-layout (third ty)))
               ((hash-map hash-set)     ; (and how it hashes)
                (let ((hasher (type-layout (car (last ty)))))
                  (and hasher (struct-layout (list (layout 32 8 1) hasher) nil))))
               ((btree-map btree-set linked-list) (layout 24 8))
               (vec-deque (layout 32 8 (ash 1 63)))
               (binary-heap (layout 24 8 (ash 1 63)))
               (t nil))))))
