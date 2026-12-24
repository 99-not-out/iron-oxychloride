;;;; rt-hash.lisp -- HashMap and HashSet at run time
;;;;
;;;; A HashMap is a Lisp hash table whose test is RUST-EQUAL: `==`, as Rust
;;;; has it. A HashSet is one that holds each of its elements under itself,
;;;; and whose test goes by another name, RUST-SET-EQUAL: so a set can be told
;;;; from a map that happens to hold a value under itself (HASH-SET-P).
;;;; GETHASH, MAPHASH and HASH-TABLE-COUNT work on both from Lisp.
;;;;
;;;; Rust hands out the entries of a map in an order that is different each
;;;; time a program runs. Here they come in the order they went in, until
;;;; something is taken out. A program must not count on either.

(in-package :clrust)

(defun rust-hash (x)
  "A hash code for the Rust value X: the same for any two that RUST-EQUAL
calls equal, which is all that #[derive(Hash)] promises."
  (typecase x
    (string (sxhash x))
    (vector (let ((hash (sxhash (length x))))
              (loop for item across x
                    do (setf hash (sb-int:mix hash (rust-hash item))))
              hash))
    (loc (rust-hash (loc-value x)))
    (structure-object
     (let ((own (impl-of x :hash)))     ; where `==` is its own, so is this
       (if own
           (funcall own x)
           (let ((hash (sxhash (type-of x))))
             (dolist (name (struct-slot-names x) hash)
               (setf hash (sb-int:mix hash (rust-hash (slot-value x name)))))))))
    (t (sxhash x))))

;;; Two paths are one when their components are, however they are written:
;;; `a//b` is `a/b`.
(defun fs-path-hash (path)
  (rust-hash (coerce (fs-path-components path) 'vector)))

(setf (getf (get 'fs-path 'rust-impls) :hash) 'fs-path-hash)

(defun make-hash-map (&optional (capacity 0))
  "HashMap::new, and with_capacity."
  (make-hash-table :test 'rust-equal :hash-function 'rust-hash :size (max capacity 7)))

(defun rust-set-equal (a b)
  "RUST-EQUAL, by the name that a HashSet has for its test."
  (rust-equal a b))

(defun make-hash-set (&optional (capacity 0))
  "HashSet::new, and with_capacity."
  (make-hash-table :test 'rust-set-equal :hash-function 'rust-hash :size (max capacity 7)))

(defun hash-set-p (table)
  "Is the hash table TABLE a HashSet? An element of a set and the value it is
kept under are one thing, with one owner; a key of a map and its value are two,
though a program may have put the same `Rc` in as both."
  (eq (hash-table-test table) 'rust-set-equal))

(defun make-table-like (table)
  "An empty table of TABLE's kind, with room for what TABLE holds."
  (if (hash-set-p table)
      (make-hash-set (hash-table-count table))
      (make-hash-map (hash-table-count table))))

(declaim (inline key-value))
(defun key-value (key)
  "What a map is asked about: the key itself, from behind a `&mut` if need be."
  (if (loc-p key) (loc-value key) key))

(defun option-of-entry (value found)
  (if found (some value) :none))

;;; ------------------------------------------------------------------
;;; HashMap<K, V>

(defun hash-map-insert (map key value)
  "HashMap::insert => what KEY held before. A key that is there already stays."
  (multiple-value-bind (old found) (gethash key map)
    (setf (gethash key map) value)
    (option-of-entry old found)))

(defun hash-map-get (map key)
  (multiple-value-call #'option-of-entry (gethash (key-value key) map)))

(defun hash-map-get-mut (map key)
  "HashMap::get_mut, where the value is not an object that can be changed
in place: a locative to where the map keeps it."
  (let ((key (key-value key)))
    (if (nth-value 1 (gethash key map))
        (some (locative (gethash key map)))
        :none)))

(defun hash-map-contains-key (map key)
  (nth-value 1 (gethash (key-value key) map)))

(defun hash-map-index (map key)
  "map[&key]"
  (multiple-value-bind (value found) (gethash (key-value key) map)
    (if found value (panic "no entry found for key"))))

(defun hash-map-remove (map key)
  (let ((key (key-value key)))
    (multiple-value-bind (value found) (gethash key map)
      (when found (remhash key map))
      (option-of-entry value found))))

(defun stored-key (map key)
  "The key of MAP that is equal to KEY: the map's own, which a program can
tell from KEY when its `==` does not look at everything."
  (loop for mine being the hash-keys of map
        when (rust-equal mine key) return mine))

(defun hash-map-get-key-value (map key)
  (let ((key (key-value key)))
    (multiple-value-bind (value found) (gethash key map)
      (if found (some (vector (stored-key map key) value)) :none))))

(defun hash-map-remove-entry (map key)
  (let ((entry (hash-map-get-key-value map key)))
    (when (some-p entry) (remhash (key-value key) map))
    entry))

(defun hash-map-entries (map)
  (loop for key being the hash-keys of map using (hash-value value)
        collect (vector key value)))

(defun hash-map-iter (map)
  "The entries of MAP as (key, value) tuples, as they are when this is called."
  (list-iter (hash-map-entries map)))

(defun hash-map-iter-mut (map)
  "The entries of MAP, each value as a locative to where the map keeps it."
  (list-iter (loop for key being the hash-keys of map
                   collect (let ((key key))
                             (vector key (locative (gethash key map)))))))

(defun hash-map-keys (map)
  (list-iter (loop for key being the hash-keys of map collect key)))

(defun hash-map-values (map)
  (list-iter (loop for value being the hash-values of map collect value)))

(defun hash-map-values-mut (map)
  (list-iter (loop for key being the hash-keys of map
                   collect (let ((key key)) (locative (gethash key map))))))

(defun hash-map-drain (map)
  (prog1 (hash-map-iter map) (clrhash map)))

(defun hash-map-clear (map) (clrhash map) nil)

(defun hash-map-extend (map entries &optional how)
  "HashMap::extend. With HOW, which says how the map is dropped (see DROP-AS):
a value that gives way to another is dropped, and so is the key that came
with the other, for the map keeps its own."
  (do-iter (entry entries)
    (let ((key (aref entry 0)))
      (when how
        (multiple-value-bind (old found) (gethash key map)
          (when found
            (drop-as old (third how))
            (drop-as key (second how)))))
      (setf (gethash key map) (aref entry 1))))
  nil)

(defun iter-collect-map (entries)
  (let ((map (make-hash-map)))
    (hash-map-extend map entries)
    map))

(defun hash-map-retain (map keep by-locative &optional how)
  "HashMap::retain: KEEP is asked about each key and the `&mut` to its value.
With HOW, which says how the map is dropped, what is not kept is dropped."
  (declare (type function keep))
  (dolist (entry (hash-map-entries map))
    (let ((key (aref entry 0)))
      (unless (funcall keep key (if by-locative (locative (gethash key map)) (aref entry 1)))
        (when how
          (drop-as (gethash key map) (third how))
          (drop-as key (second how)))
        (remhash key map))))
  nil)

;;; map.entry(key): the place in the map where KEY is, or would be

(defstruct (map-entry (:constructor make-map-entry (map key)) (:copier nil))
  map key)

(defun entry-or-insert-with (entry make by-locative &optional key-how)
  "Entry::or_insert_with: put what MAKE returns under the key if nothing is
there. => the `&mut` to what is there now. Where something is there, the map
has a key of its own: the one the entry was given is dropped, as KEY-HOW says."
  (declare (type function make))
  (let ((map (map-entry-map entry)) (key (map-entry-key entry)))
    (multiple-value-bind (value found) (gethash key map)
      (cond ((not found)
             (setf value (funcall make)
                   (gethash key map) value))
            (key-how (drop-as key key-how)))
      (if by-locative (locative (gethash key map)) value))))

(defun entry-or-insert (entry value by-locative &optional how key-how)
  "Entry::or_insert. Where something is there already, VALUE is not wanted:
it is dropped, as HOW says."
  (let ((used nil))
    (prog1 (entry-or-insert-with entry (lambda () (setf used t) value) by-locative key-how)
      (when (and how (not used)) (drop-as value how)))))

(defun entry-and-modify (entry change by-locative)
  "Entry::and_modify: CHANGE is given the `&mut` to the value, if there is one."
  (declare (type function change))
  (let ((map (map-entry-map entry)) (key (map-entry-key entry)))
    (multiple-value-bind (value found) (gethash key map)
      (when found
        (funcall change (if by-locative (locative (gethash key map)) value)))))
  entry)

;;; ------------------------------------------------------------------
;;; HashSet<T>

(defun hash-set-insert (set item)
  "HashSet::insert => was it new? One that is there already stays."
  (cond ((nth-value 1 (gethash item set)) nil)
        (t (setf (gethash item set) item) t)))

(defun hash-set-replace (set item)
  "HashSet::replace: ITEM goes in, in place of its equal. => the one it replaced"
  (multiple-value-bind (old found) (gethash item set)
    (when found (remhash item set))
    (setf (gethash item set) item)
    (option-of-entry old found)))

(defun hash-set-remove (set item)
  (remhash (key-value item) set))

(defun hash-set-take (set item)
  (hash-map-remove set item))

(defun hash-set-extend (set items &optional how)
  (do-iter (item items)
    (unless (hash-set-insert set item)
      (drop-as item how)))              ; the set has one like it
  nil)

(defun iter-collect-set (items)
  (let ((set (make-hash-set)))
    (hash-set-extend set items)
    set))

(defun hash-set-retain (set keep &optional how)
  (declare (type function keep))
  (dolist (item (loop for item being the hash-keys of set collect item))
    (unless (funcall keep item)
      (remhash item set)
      (drop-as item how)))
  nil)

(defun hash-set-drain (set)
  (prog1 (hash-map-keys set) (clrhash set)))

(defun hash-set-union (a b)
  "The elements of A, then those of B that A lacks."
  (list-iter (nconc (loop for item being the hash-keys of a collect item)
                    (loop for item being the hash-keys of b
                          unless (nth-value 1 (gethash item a)) collect item))))

(defun hash-set-difference (a b)
  (list-iter (loop for item being the hash-keys of a
                   unless (nth-value 1 (gethash item b)) collect item)))

(defun hash-set-intersection (a b)
  (list-iter (loop for item being the hash-keys of a
                   when (nth-value 1 (gethash item b)) collect item)))

(defun hash-set-symmetric-difference (a b)
  (list-iter (nconc (loop for item being the hash-keys of a
                          unless (nth-value 1 (gethash item b)) collect item)
                    (loop for item being the hash-keys of b
                          unless (nth-value 1 (gethash item a)) collect item))))

(defun hash-set-subset-p (a b)
  (loop for item being the hash-keys of a
        always (nth-value 1 (gethash item b))))

(defun hash-set-disjoint-p (a b)
  (loop for item being the hash-keys of a
        never (nth-value 1 (gethash item b))))

;;; ------------------------------------------------------------------
;;; What the runtime does with any value, done with these

(defun clone-hash-table (table)
  (let ((copy (make-table-like table))
        (set (hash-set-p table)))
    (maphash (lambda (key value)
               ;; (a set's element is its own value: one clone serves as both)
               (let ((key* (clone-value key)))
                 (setf (gethash key* copy) (if set key* (clone-value value)))))
             table)
    copy))

(defun hash-tables-equal (a b)
  "`==` on two maps, or on two sets: the same keys, with equal values."
  (and (= (hash-table-count a) (hash-table-count b))
       (loop for key being the hash-keys of a using (hash-value value)
             always (multiple-value-bind (other found) (gethash key b)
                      (and found (rust-equal value other))))))

(defun assign-hash-table (target source)
  "`*map = other`: TARGET comes to hold what SOURCE holds."
  (unless (eq target source)
    (clrhash target)
    (maphash (lambda (key value) (setf (gethash key target) value)) source)))

;;; {:?}

(setf (get 'hash-map 'debug-writer)
      (lambda (map type stream indent)
        (destructuring-bind (key-type value-type) (cddr type)
          (write-items stream indent "{" "}"
                       (loop for key being the hash-keys of map using (hash-value value)
                             collect (let ((key key) (value value))
                                       (cons nil (lambda (stream indent)
                                                   (write-debug key key-type stream indent)
                                                   (write-string ": " stream)
                                                   (write-debug value value-type stream indent))))))))
      (get 'hash-set 'debug-writer)
      (lambda (set type stream indent)
        (write-items stream indent "{" "}"
                     (loop for item being the hash-keys of set
                           collect (debug-item item (third type))))))
