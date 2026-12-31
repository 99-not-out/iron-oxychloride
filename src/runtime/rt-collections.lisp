;;;; rt-collections.lisp -- the other collections of std::collections at run
;;;; time: VecDeque and LinkedList, BinaryHeap, BTreeMap and BTreeSet.
;;;;
;;;; A VecDeque and a LinkedList are each what a Vec is: a vector that can
;;;; grow, with its elements in order from the front. So everything that walks
;;;; a Vec, prints one, clones one or drops one does the same for these. What
;;;; that costs is at the front: to put something there, or take it away,
;;;; moves everything behind it along by one place.
;;;;
;;;; A BinaryHeap is such a vector too, kept as a heap: no element is less
;;;; than the two at twice its place and one or two more. The order that
;;;; leaves open is one a program can see, by looking through the heap or by
;;;; asking it for one of two equals, so it is kept here the way Rust's
;;;; library keeps it: what is sifted, how far, and past which of two equals.
;;;;
;;;; A BTreeMap is a SORTED-MAP: a row of its keys in ascending order, with a
;;;; row of their values beside it. A BTreeSet is one with no values. A key is
;;;; found by halving the row, and that goes by RUST-COMPARE: by `Ord` and
;;;; nothing else, as a BTreeMap has it, so that two keys which compare as
;;;; equal are one key whatever `==` and `Hash` would make of them. A key that
;;;; goes in, or comes out, moves what is on the shorter side of it along by a
;;;; place: nothing, at either end. What a map and a set are asked is asked in
;;;; rt-hash.lisp, of these and of hash tables alike.

(in-package :clrust.runtime)

;;; ------------------------------------------------------------------
;;; VecDeque<T> and LinkedList<T>

(defun queue-pop-front (q)
  "pop_front: what was first, if anything was."
  (if (zerop (length q)) :none (some (vec-remove q 0))))

(declaim (inline deque-ref (setf deque-ref)))

(defun deque-out-of-bounds ()
  (panic "out of bounds access"))

(defun deque-ref (q i)
  "queue[i]"
  (declare (type vector q))
  (if (and (typep i 'fixnum) (< -1 i (length q)))
      (aref q i)
      (deque-out-of-bounds)))

(defun (setf deque-ref) (value q i)
  (declare (type vector q))
  (if (and (typep i 'fixnum) (< -1 i (length q)))
      (setf (aref q i) value)
      (progn (deque-out-of-bounds) value)))

(defun deque-insert (q i x)
  (unless (<= i (length q)) (panic "index out of bounds"))
  (vec-insert q i x))

(defun deque-remove (q i)
  "VecDeque::remove: what was at I, if there was anything there."
  (if (< i (length q)) (some (vec-remove q i)) :none))

(defun deque-swap (q i j)
  (let ((n (length q)))
    (unless (< i n) (panic "assertion failed: i < self.len()"))
    (unless (< j n) (panic "assertion failed: j < self.len()"))
    (rotatef (aref q i) (aref q j))
    nil))

(defun deque-rotate-left (q n)
  (unless (<= n (length q)) (panic "assertion failed: n <= self.len()"))
  (slice-rotate-left q n))

(defun deque-rotate-right (q n)
  (unless (<= n (length q)) (panic "assertion failed: n <= self.len()"))
  (slice-rotate-left q (- (length q) n)))

(defun deque-split-off (q at)
  (unless (<= at (length q)) (panic "`at` out of bounds"))
  (vec-split-off q at))

(defun linked-list-split-off (q at)
  (unless (<= at (length q)) (panic "Cannot split off at a nonexistent index"))
  (vec-split-off q at))

(defun deque-swap-remove-back (q i)
  "The element at I, whose place the last one takes."
  (if (< i (length q)) (some (vec-swap-remove q i)) :none))

(defun deque-swap-remove-front (q i)
  "The element at I, whose place the first one takes."
  (cond ((< i (length q))
         (rotatef (aref q 0) (aref q i))
         (some (vec-remove q 0)))
        (t :none)))

(defun deque-range (q bounds)
  "VecDeque::range: BOUNDS are as SLICE-RANGE takes them."
  (multiple-value-bind (start end) (slice-range bounds (length q))
    (vec-iter (slice q start end))))

(defun deque-range-mut (q bounds)
  "The same, each element as a locative to where the queue keeps it."
  (multiple-value-bind (start end) (slice-range bounds (length q))
    (vec-iter-mut (slice q start end))))

;;; {:?}: as a Vec shows

(flet ((row (value type stream indent)
         (write-items stream indent "[" "]"
                      (loop for item across value collect (debug-item item (third type))))))
  (setf (get 'vec-deque 'debug-writer) #'row
        (get 'linked-list 'debug-writer) #'row))

;;; Parts of a Vec that are taken out of it

(defun vec-splice (v bounds instead)
  "Vec::splice: what the iterator INSTEAD gives goes where the range BOUNDS
of V was; an iterator over what was there."
  (multiple-value-bind (start end) (slice-range bounds (length v))
    (let ((removed (subseq v start end)) (after (subseq v end)))
      (setf (fill-pointer v) start)
      (do-iter (item instead) (vector-push-extend item v))
      (loop for item across after do (vector-push-extend item v))
      (vec-iter removed))))

(defun vec-extract-if (v bounds passes by-locative)
  "extract_if: each element of the range BOUNDS of V that PASSES says yes to
of the `&mut` to it, taken out of V as it is asked for."
  (declare (type function passes) (type (and vector (not simple-array)) v))
  (multiple-value-bind (at end) (slice-range bounds (length v))
    (declare (type fixnum at end))
    (make-iter
     (lambda ()
       (loop
         (when (>= at end) (return '%done))
         (cond ((funcall passes (if by-locative (let ((at at)) (locative (aref v at))) (aref v at)))
                (let ((item (aref v at)))
                  (replace v v :start1 at :start2 (1+ at))
                  (decf (fill-pointer v))
                  (decf end)
                  (return item)))
               (t (incf at))))))))

;;; ------------------------------------------------------------------
;;; BinaryHeap<T>
;;;
;;; A heap is a Vec, and has nowhere to keep the order of what it holds. So
;;; each of these that needs the order is handed it, as COMPARE, where the
;;; elements have an order of their own (see ORDERING-BY in rt-values.lisp):
;;; the compiler knows their type. Lisp code that works on such a heap hands
;;; it over likewise.

(declaim (inline heap-not-above))
(defun heap-not-above (a b compare)
  "`a <= b`, by COMPARE"
  (if compare
      (not (eq (funcall (the function compare) a b) :greater))
      (not (plusp (the fixnum (rust-compare a b))))))

(defun heap-sift-up (heap start pos &optional compare)
  "What is at POS goes up, towards START, past everything it is greater than.
=> where it comes to rest"
  (declare (type fixnum start pos))
  (let ((item (aref heap pos)))
    (loop while (> pos start)
          do (let ((parent (ash (1- pos) -1)))
               (when (heap-not-above item (aref heap parent) compare) (return))
               (setf (aref heap pos) (aref heap parent)
                     pos parent)))
    (setf (aref heap pos) item)
    pos))

(defun heap-sift-down (heap pos &optional (end (length heap)) compare)
  "What is at POS goes down, as far as the greater of the two below it is
greater than it is, among what is before END. => where it comes to rest"
  (declare (type fixnum pos end))
  (let ((item (aref heap pos))
        (child (1+ (* 2 pos))))
    (declare (type fixnum child))
    (loop while (<= child (max 0 (- end 2)))
          do (when (heap-not-above (aref heap child) (aref heap (1+ child)) compare)
               (incf child))
             (when (heap-not-above (aref heap child) item compare)
               (setf (aref heap pos) item)
               (return-from heap-sift-down pos))
             (setf (aref heap pos) (aref heap child)
                   pos child
                   child (1+ (* 2 pos))))
    ;; one alone below it
    (when (and (= child (1- end)) (not (heap-not-above (aref heap child) item compare)))
      (setf (aref heap pos) (aref heap child)
            pos child))
    (setf (aref heap pos) item)
    pos))

(defun heap-sift-down-to-bottom (heap pos &optional compare)
  "What is at POS goes all the way down, by the greater of the two below it
each time, and then up again as far as it belongs: it came from the bottom,
and is likely to belong there."
  (declare (type fixnum pos))
  (let* ((end (length heap))
         (start pos)
         (item (aref heap pos))
         (child (1+ (* 2 pos))))
    (declare (type fixnum end child))
    (loop while (<= child (max 0 (- end 2)))
          do (when (heap-not-above (aref heap child) (aref heap (1+ child)) compare)
               (incf child))
             (setf (aref heap pos) (aref heap child)
                   pos child
                   child (1+ (* 2 pos))))
    (when (= child (1- end))
      (setf (aref heap pos) (aref heap child)
            pos child))
    (setf (aref heap pos) item)
    (heap-sift-up heap start pos compare)))

(defun heap-rebuild (heap &optional compare)
  "Make a heap of HEAP, whatever order it is in."
  (let ((end (length heap)))
    (loop for n from (1- (ash end -1)) downto 0
          do (heap-sift-down heap n end compare)))
  heap)

(defun heap-rebuild-tail (heap start &optional compare)
  "HEAP is a heap as far as START, and what is after that was put there
since. Each of those is sifted up; or, where that would be more work than
making a heap of the lot, a heap is made of the lot."
  (declare (type fixnum start))
  (let ((len (length heap)))
    (unless (= start len)
      (let ((tail (- len start)))
        (if (cond ((< start tail) t)
                  ((<= len 2048) (< (* 2 len) (* tail (1- (integer-length start)))))
                  (t (< (* 2 len) (* tail 11))))
            (heap-rebuild heap compare)
            (loop for at from start below len do (heap-sift-up heap 0 at compare))))))
  nil)

(defun heap-from (items &optional compare)
  "BinaryHeap::from, and what `collect` makes one of: ITEMS, a Vec that is
nobody else's, as a heap."
  (heap-rebuild items compare))

(defun heap-push (heap item &optional compare)
  (let ((at (length heap)))
    (vector-push-extend item heap)
    (heap-sift-up heap 0 at compare)
    nil))

(defun heap-pop (heap &optional compare)
  "pop: the greatest. What was last takes its place, and is sifted down."
  (if (zerop (length heap))
      :none
      (let ((item (vector-pop heap)))
        (unless (zerop (length heap))
          (rotatef item (aref heap 0))
          (heap-sift-down-to-bottom heap 0 compare))
        (some item))))

(defun heap-into-sorted-vec (heap &optional compare)
  "into_sorted_vec: the greatest goes to the end, time after time."
  (let ((end (length heap)))
    (loop while (> end 1)
          do (decf end)
             (rotatef (aref heap 0) (aref heap end))
             (heap-sift-down heap 0 end compare))
    heap))

(defun heap-extend (heap items &optional compare)
  (let ((start (length heap)))
    (do-iter (item items) (vector-push-extend item heap))
    (heap-rebuild-tail heap start compare)))

(defun heap-append (heap other &optional compare)
  "append: what OTHER has goes into HEAP. The longer of the two is the one
that is added to, so they change places first if that is OTHER."
  (when (< (length heap) (length other))
    (let ((mine (copy-seq heap)))
      (assign-into heap other)
      (assign-into other mine)))
  (let ((start (length heap)))
    (loop for item across other do (vector-push-extend item heap))
    (setf (fill-pointer other) 0)
    (heap-rebuild-tail heap start compare)))

(defun heap-retain (heap keep &optional how compare)
  "retain: what KEEP says no to goes, and is dropped as HOW says. The heap is
a heap still as far as the first that went."
  (declare (type function keep))
  (let ((first-gone nil)
        (kept 0))
    (declare (type fixnum kept))
    (loop for at from 0 below (length heap)
          do (let ((item (aref heap at)))
               (cond ((funcall keep item)
                      (setf (aref heap kept) item)
                      (incf kept))
                     (t (unless first-gone (setf first-gone at))
                        (drop-as item how)))))
    (setf (fill-pointer heap) kept)
    (when first-gone (heap-rebuild-tail heap first-gone compare))
    nil))

(defun heap-drain (heap)
  "drain: an iterator over what HEAP has, as it lies; and HEAP has nothing."
  (prog1 (vec-iter (copy-seq heap))
    (setf (fill-pointer heap) 0)))

(setf (get 'binary-heap 'debug-writer) (get 'vec-deque 'debug-writer))

;;; ------------------------------------------------------------------
;;; BTreeMap<K, V> and BTreeSet<T>: the row

(defstruct (sorted-map (:constructor %make-sorted-map (keys vals &optional compare))
                       (:copier nil))
  "A BTreeMap; or a BTreeSet, where VALS is NIL. The keys are in KEYS from
START to END, in ascending order, and the value of each is at the same place
in VALS. What is outside that is room to grow into, at either end. COMPARE
is the order of the keys, where their type has one of its own: a function of
two keys that gives :LESS, :EQUAL or :GREATER, which the compiler hands over
when the map is made (docs/adr/0022). Where it is NIL, as in a map that Lisp
made without saying, the keys are in the order that RUST-COMPARE has."
  (keys #() :type simple-vector)
  (vals nil :type (or null simple-vector))
  (start 0 :type fixnum)
  (end 0 :type fixnum)
  (compare nil :type (or null function)))

(defun make-btree-map (&optional compare)
  "BTreeMap::new, of keys that are in order by COMPARE"
  (%make-sorted-map (make-array 8 :initial-element 0) (make-array 8 :initial-element 0)
                    compare))

(defun make-btree-set (&optional compare)
  "BTreeSet::new"
  (%make-sorted-map (make-array 8 :initial-element 0) nil compare))

(declaim (inline sorted-set-p sorted-count sorted-order))
(defun sorted-set-p (m) (null (sorted-map-vals m)))
(defun sorted-count (m) (- (sorted-map-end m) (sorted-map-start m)))
(defun sorted-order (compare a b)
  "-1, 0 or 1: how the key A stands to the key B, by COMPARE, which is a map's."
  (if compare
      (ordering-sign (funcall (the function compare) a b))
      (rust-compare a b)))

(defun sorted-position (m key)
  "Where KEY is in M's rows, and true; or where it would go, and false."
  (let ((keys (sorted-map-keys m))
        (low (sorted-map-start m))
        (high (sorted-map-end m))
        (compare (sorted-map-compare m)))
    (declare (type fixnum low high))
    (loop while (< low high)
          do (let* ((mid (ash (+ low high) -1))
                    (c (sorted-order compare key (svref keys mid))))
               (declare (type fixnum mid c))
               (cond ((zerop c) (return-from sorted-position (values mid t)))
                     ((minusp c) (setf high mid))
                     (t (setf low (1+ mid))))))
    (values low nil)))

(defun sorted-get (key m)
  "GETHASH, of a SORTED-MAP: the value of KEY, and whether it has one. What
a set holds under a key is the key that it has."
  (multiple-value-bind (at found) (sorted-position m key)
    (if found
        (values (svref (or (sorted-map-vals m) (sorted-map-keys m)) at) t)
        (values nil nil))))

(defun sorted-stored-key (m key)
  "The key of M that compares as equal to KEY: M's own."
  (multiple-value-bind (at found) (sorted-position m key)
    (and found (svref (sorted-map-keys m) at))))

(defun sorted-open (m at)
  "Make a free place in M's rows for a key that goes before the one AT.
=> where it is."
  (let* ((keys (sorted-map-keys m))
         (vals (sorted-map-vals m))
         (start (sorted-map-start m))
         (end (sorted-map-end m))
         (room (length keys))
         (count (- end start))
         (before (- at start))
         (after (- end at))
         (to-the-right (<= after before))) ; the shorter side is the one to move
    (declare (type fixnum start end room count before after))
    (flet ((laid-out (new-keys new-vals new-start)
             ;; the rows again from NEW-START, with a gap before what was AT
             (let ((slot (+ new-start before)))
               (flet ((lay (new old)
                        (if (< new-start start)
                            (progn (replace new old :start1 new-start :start2 start :end2 at)
                                   (replace new old :start1 (1+ slot) :start2 at :end2 end))
                            (progn (replace new old :start1 (1+ slot) :start2 at :end2 end)
                                   (replace new old :start1 new-start :start2 start :end2 at)))
                        (when (eq new old)
                          (fill new 0 :end new-start)
                          (fill new 0 :start (+ new-start count 1)))))
                 (lay new-keys keys)
                 (when vals (lay new-vals vals)))
               (setf (sorted-map-keys m) new-keys
                     (sorted-map-vals m) new-vals
                     (sorted-map-start m) new-start
                     (sorted-map-end m) (+ new-start count 1))
               slot)))
      (cond ((and to-the-right (< end room))
             (replace keys keys :start1 (1+ at) :start2 at :end2 end)
             (when vals (replace vals vals :start1 (1+ at) :start2 at :end2 end))
             (setf (sorted-map-end m) (1+ end))
             at)
            ((and (not to-the-right) (plusp start))
             (replace keys keys :start1 (1- start) :start2 start :end2 at)
             (when vals (replace vals vals :start1 (1- start) :start2 start :end2 at))
             (setf (sorted-map-start m) (1- start))
             (1- at))
            ;; that side is against the end of its room. Where there is room
            ;; enough at the other end, the rows go back to the middle of it;
            ;; where there is little, they get twice the room.
            ((< (* 4 count) (* 3 room))
             (laid-out keys vals (ash (- room count 1) -1)))
            (t
             (let ((more (* 2 room)))
               (laid-out (make-array more :initial-element 0)
                         (and vals (make-array more :initial-element 0))
                         (ash (- more count 1) -1))))))))

(defun sorted-put (key value m)
  "(SETF GETHASH), of a SORTED-MAP. A key that M has already stays, and its
value gives way to VALUE."
  (multiple-value-bind (at found) (sorted-position m key)
    (let ((slot (if found at (sorted-open m at))))
      (unless found
        (setf (svref (sorted-map-keys m) slot) key))
      (let ((vals (sorted-map-vals m)))
        (when vals (setf (svref vals slot) value)))))
  value)

;; (setf (sorted-get key map) value), as of GETHASH. For a set: (setf (sorted-get item set) t)
(defsetf sorted-get (key m) (value) `(sorted-put ,key ,value ,m))

(defun sorted-supplant (m key value key-how value-how)
  "KEY and VALUE go into M. Where M has a key that compares as equal to KEY,
that key goes out and its value with it: they are dropped, as KEY-HOW and
VALUE-HOW say (see DROP-AS), the key first."
  (multiple-value-bind (at found) (sorted-position m key)
    (cond (found
           (let ((keys (sorted-map-keys m))
                 (vals (sorted-map-vals m)))
             (drop-as (svref keys at) key-how)
             (setf (svref keys at) key)
             (when vals
               (drop-as (svref vals at) value-how)
               (setf (svref vals at) value))))
          (t
           (let ((slot (sorted-open m at)))
             (setf (svref (sorted-map-keys m) slot) key)
             (when (sorted-map-vals m)
               (setf (svref (sorted-map-vals m) slot) value))))))
  nil)

(defun sorted-remove-at (m at)
  "Take the key AT, and its value, out of M's rows."
  (let* ((keys (sorted-map-keys m))
         (vals (sorted-map-vals m))
         (start (sorted-map-start m))
         (end (sorted-map-end m)))
    (declare (type fixnum start end))
    (cond ((< (- at start) (- end at 1))
           (replace keys keys :start1 (1+ start) :start2 start :end2 at)
           (setf (svref keys start) 0)
           (when vals
             (replace vals vals :start1 (1+ start) :start2 start :end2 at)
             (setf (svref vals start) 0))
           (setf (sorted-map-start m) (1+ start)))
          (t
           (replace keys keys :start1 at :start2 (1+ at) :end2 end)
           (setf (svref keys (1- end)) 0)
           (when vals
             (replace vals vals :start1 at :start2 (1+ at) :end2 end)
             (setf (svref vals (1- end)) 0))
           (setf (sorted-map-end m) (1- end)))))
  nil)

(defun sorted-remove (key m)
  "REMHASH, of a SORTED-MAP: true if KEY was there."
  (multiple-value-bind (at found) (sorted-position m key)
    (when found
      (sorted-remove-at m at)
      t)))

(defun sorted-clear (m)
  (fill (sorted-map-keys m) 0)
  (when (sorted-map-vals m) (fill (sorted-map-vals m) 0))
  (setf (sorted-map-start m) 0
        (sorted-map-end m) 0)
  nil)

(defmacro do-sorted ((key value m &optional (from nil from-p) below) &body body)
  "Run BODY for each key of the SORTED-MAP M and its value, in order: for a
set, the key is its own value. With FROM and BELOW, for the keys at those
places alone. A NIL block surrounds it. M is as it was when this began."
  (let ((keys (gensym "KEYS")) (vals (gensym "VALS")) (i (gensym "I")) (map (gensym "MAP")))
    `(let* ((,map ,m)
            (,keys (sorted-map-keys ,map))
            (,vals (or (sorted-map-vals ,map) ,keys)))
       (loop for ,i of-type fixnum from ,(if from-p from `(sorted-map-start ,map))
               below ,(if from-p below `(sorted-map-end ,map))
             do (let ((,key (svref ,keys ,i)) (,value (svref ,vals ,i)))
                  (declare (ignorable ,key ,value))
                  ,@body)))))

(defun sorted-entry-at (m at)
  "What M has AT: the key and its value, as a tuple; or the element of a set."
  (let ((vals (sorted-map-vals m))
        (key (svref (sorted-map-keys m) at)))
    (if vals (vector key (svref vals at)) key)))

;;; ------------------------------------------------------------------
;;; What only a map or a set that is in order can be asked

(defun sorted-end-entry (m last)
  "first_key_value and last_key_value; first and last, of a set."
  (if (zerop (sorted-count m))
      :none
      (some (sorted-entry-at m (if last (1- (sorted-map-end m)) (sorted-map-start m))))))

(defun sorted-pop (m last)
  "pop_first and pop_last."
  (if (zerop (sorted-count m))
      :none
      (let* ((at (if last (1- (sorted-map-end m)) (sorted-map-start m)))
             (entry (sorted-entry-at m at)))
        (sorted-remove-at m at)
        (some entry))))

(defun sorted-bounds (m bounds)
  "The places in M's rows that BOUNDS takes in: from one, and below another.
BOUNDS is what the compiler makes of `a..b`, for keys: whether there is a
lower bound, :AFTER for one that is not in the range itself; the bound; the
same of the upper one, and whether that is `..=`."
  (destructuring-bind (lower-p lower upper-p upper inclusive) bounds
    (when (and lower-p upper-p)
      (let ((order (sorted-order (sorted-map-compare m) lower upper)))
        (declare (type fixnum order))
        (cond ((plusp order)
               (panic (format nil "range start is greater than range end in ~:[BTreeMap~;BTreeSet~]"
                              (sorted-set-p m))))
              ((and (zerop order) (eq lower-p :after) (not inclusive))
               (panic (format nil "range start and end are equal and excluded in ~:[BTreeMap~;BTreeSet~]"
                              (sorted-set-p m)))))))
    (let ((from (if lower-p
                    (multiple-value-bind (at found) (sorted-position m lower)
                      (if (and found (eq lower-p :after)) (1+ at) at))
                    (sorted-map-start m)))
          (below (if upper-p
                     (multiple-value-bind (at found) (sorted-position m upper)
                       (if (and found inclusive) (1+ at) at))
                     (sorted-map-end m))))
      (values from (max from below)))))

(defun sorted-range (m bounds &optional by-locative)
  "BTreeMap::range, and range_mut where a `&mut V` is the value itself;
BTreeSet::range. With BY-LOCATIVE, range_mut where a `&mut V` is a locative
to where the map keeps the value."
  (multiple-value-bind (from below) (sorted-bounds m bounds)
    (let ((vals (sorted-map-vals m)))
      (both-ends
       (if by-locative
           (loop for at from from below below
                 collect (let ((at at))
                           (vector (svref (sorted-map-keys m) at) (locative (svref vals at)))))
           (loop for at from from below below collect (sorted-entry-at m at)))))))

(defun sorted-split-off (m key)
  "split_off: what M has from KEY on, in a map or a set of its own."
  (let* ((key (if (loc-p key) (loc-value key) key))
         (at (values (sorted-position m key)))
         (end (sorted-map-end m))
         (n (- end at))
         (room (max 8 n)))
    (flet ((tail (row)
             (and row
                  (let ((new (make-array room :initial-element 0)))
                    (replace new row :start2 at :end2 end)
                    (fill row 0 :start at :end end)
                    new))))
      (let ((rest (%make-sorted-map (tail (sorted-map-keys m)) (tail (sorted-map-vals m))
                                    (sorted-map-compare m))))
        (setf (sorted-map-end rest) n
              (sorted-map-end m) at)
        rest))))

(defun iter-collect-sorted-map (entries &optional how compare)
  "What `collect` and `from` make a BTreeMap of. Of two entries whose keys
compare as equal, the later is the one that is kept, its key and its value, and
the earlier is dropped. HOW: how the map is dropped. COMPARE: the order of
its keys, as MAKE-BTREE-MAP is handed it."
  (let ((map (make-btree-map compare)))
    (do-iter (entry entries)
      (sorted-supplant map (aref entry 0) (aref entry 1) (second how) (third how)))
    map))

(defun iter-collect-sorted-set (items &optional how compare)
  "The same, of a BTreeSet. HOW: how an element of it is dropped."
  (let ((set (make-btree-set compare)))
    (do-iter (item items)
      (sorted-supplant set item nil how nil))
    set))

;;; ------------------------------------------------------------------
;;; What the runtime does with any value, done with these

(defun sorted-map-copy (m key-copy value-copy)
  "A map, or a set, like M: of what KEY-COPY makes of each key, and
VALUE-COPY of each value."
  (declare (type function key-copy value-copy))
  (let* ((n (sorted-count m))
         (room (max 8 n))
         (keys (make-array room :initial-element 0))
         (vals (and (sorted-map-vals m) (make-array room :initial-element 0)))
         (i 0))
    (declare (type fixnum i))
    (do-sorted (key value m)
      (setf (svref keys i) (funcall key-copy key))
      (when vals (setf (svref vals i) (funcall value-copy value)))
      (incf i))
    (let ((copy (%make-sorted-map keys vals (sorted-map-compare m))))
      (setf (sorted-map-end copy) n)
      copy)))

(defun sorted-maps-equal (a b &optional (key-test #'rust-equal) (value-test #'rust-equal))
  "`==`: as many entries, and each equal to the one at its place in the
other, the keys by KEY-TEST and the values by VALUE-TEST. (This asks `==` of
the keys, where finding a key asks `Ord`.)"
  (declare (type function key-test value-test))
  (and (sorted-map-p b)
       (= (sorted-count a) (sorted-count b))
       (let ((set (sorted-set-p a))
             (other-keys (sorted-map-keys b))
             (other-vals (sorted-map-vals b))
             (i (sorted-map-start b)))
         (declare (type fixnum i))
         (do-sorted (key value a)
           (unless (and (funcall key-test key (svref other-keys i))
                        (or set (funcall value-test value (svref other-vals i))))
             (return-from sorted-maps-equal nil))
           (incf i))
         t)))

(defun sorted-maps-compare (a b &optional key-compare value-compare)
  "`cmp`, and `partial_cmp`: by the first entries that differ, a key before
its value, or else by which has fewer. KEY-COMPARE and VALUE-COMPARE put two
keys and two values in order (see ORDERING-BY in rt-values.lisp), and what
they give for the first two that are not equal is what this gives."
  (let ((set (sorted-set-p a))
        (other-keys (sorted-map-keys b))
        (other-vals (sorted-map-vals b))
        (i (sorted-map-start b))
        (end (sorted-map-end b))
        ;; (a map knows the order of its keys, where nothing else was said)
        (key-compare (or key-compare (sorted-map-compare a))))
    (declare (type fixnum i end))
    (do-sorted (key value a)
      (when (= i end) (return-from sorted-maps-compare :greater))
      (let ((o (ordering-by key-compare key (svref other-keys i))))
        (when (and (eq o :equal) (not set))
          (setf o (ordering-by value-compare value (svref other-vals i))))
        (unless (eq o :equal)
          (return-from sorted-maps-compare o)))
      (incf i))
    (if (= i end) :equal :less)))

(defun sorted-map-hash (m)
  (let ((hash (sxhash (sorted-count m)))
        (set (sorted-set-p m)))
    (do-sorted (key value m)
      (setf hash (sb-int:mix hash (rust-hash key)))
      (unless set (setf hash (sb-int:mix hash (rust-hash value)))))
    hash))

(defun sorted-map-drop (m)
  "M's owner is done with it, and nothing was said of its type: see DROP-VALUE."
  (let ((set (sorted-set-p m)))
    (do-sorted (key value m)
      (drop-value key)
      (unless set (drop-value value)))))

(setf (get 'sorted-map 'rust-impls)
      (list :eq 'sorted-maps-equal
            :cmp 'sorted-maps-compare
            :hash-code 'sorted-map-hash
            :clone (lambda (m) (sorted-map-copy m #'clone-value #'clone-value)))
      (get 'sorted-map 'dropped-by) 'sorted-map-drop)
