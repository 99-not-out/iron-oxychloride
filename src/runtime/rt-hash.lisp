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

(in-package :clrust.runtime)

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

(declaim (inline key-value))
(defun key-value (key)
  "What a map is asked about: the key itself, from behind a `&mut` if need be."
  (if (loc-p key) (loc-value key) key))

(defun option-of-entry (value found)
  (if found (some value) :none))

;;; ------------------------------------------------------------------
;;; A map or a set of either kind: a hash table, which is a HashMap or a
;;; HashSet; or a SORTED-MAP (rt-collections.lisp), which is a BTreeMap or a
;;; BTreeSet. All that follows asks its questions of a table through these, and
;;; so answers for both kinds.

(declaim (inline table-get (setf table-get) table-count))

(defun table-get (key table)
  "The value that TABLE has for KEY, and whether it has one."
  (if (hash-table-p table) (gethash key table) (sorted-get key table)))

(defun (setf table-get) (value key table)
  "A key that TABLE has already stays, and its value gives way."
  (if (hash-table-p table)
      (setf (gethash key table) value)
      (sorted-put key value table)))

(defun table-count (table)
  (if (hash-table-p table) (hash-table-count table) (sorted-count table)))

(defun table-remove (key table)
  "True if KEY was there."
  (if (hash-table-p table) (remhash key table) (sorted-remove key table)))

(defun table-clear (table)
  (if (hash-table-p table) (clrhash table) (sorted-clear table))
  nil)

(defun table-set-p (table)
  "Is TABLE a set? An element of a set and the value it is kept under are one
thing, with one owner."
  (if (hash-table-p table) (hash-set-p table) (sorted-set-p table)))

(defun table-keys (table)
  "The keys of TABLE as they are when this is called: in ascending order,
of a table that keeps them so."
  (if (hash-table-p table)
      (loop for key being the hash-keys of table collect key)
      (let ((keys '()))
        (do-sorted (key value table) (push key keys))
        (nreverse keys))))

(defun table-values (table)
  (if (hash-table-p table)
      (loop for value being the hash-values of table collect value)
      (let ((values '()))
        (do-sorted (key value table) (push value values))
        (nreverse values))))

(defun table-entries (table)
  "The entries of TABLE, each a (key, value) tuple."
  (if (hash-table-p table)
      (loop for key being the hash-keys of table using (hash-value value)
            collect (vector key value))
      (let ((entries '()))
        (do-sorted (key value table) (push (vector key value) entries))
        (nreverse entries))))

(defmacro do-table ((key value table) &body body)
  "Run BODY for each key of TABLE and its value. TABLE must not be changed
meanwhile, and BODY cannot leave early."
  (let ((tab (gensym "TABLE")) (each (gensym "EACH")))
    `(let ((,tab ,table))
       (flet ((,each (,key ,value)
                (declare (ignorable ,key ,value))
                ,@body))
         (declare (dynamic-extent #',each))
         (if (hash-table-p ,tab)
             (maphash #',each ,tab)
             (do-sorted (key value ,tab) (,each key value)))))))

(defun table-iter (table items)
  "An iterator over ITEMS, which were taken from TABLE: from either end, for
a table that keeps an order."
  (if (hash-table-p table) (list-iter items) (both-ends items)))

(defun make-table-like (table)
  "An empty table of TABLE's kind, with room for what TABLE holds."
  (cond ((not (hash-table-p table))
         (if (sorted-set-p table) (make-btree-set) (make-btree-map)))
        ((hash-set-p table) (make-hash-set (hash-table-count table)))
        (t (make-hash-map (hash-table-count table)))))

;;; ------------------------------------------------------------------
;;; HashMap<K, V> and BTreeMap<K, V>

(defun hash-map-insert (map key value)
  "insert => what KEY held before. A key that is there already stays."
  (multiple-value-bind (old found) (table-get key map)
    (setf (table-get key map) value)
    (option-of-entry old found)))

(defun hash-map-get (map key)
  (multiple-value-call #'option-of-entry (table-get (key-value key) map)))

(defun hash-map-get-mut (map key)
  "get_mut, where the value is not an object that can be changed in place: a
locative to where the map keeps it."
  (let ((key (key-value key)))
    (if (nth-value 1 (table-get key map))
        (some (locative (table-get key map)))
        :none)))

(defun hash-map-contains-key (map key)
  (nth-value 1 (table-get (key-value key) map)))

(defun hash-map-index (map key)
  "map[&key]"
  (multiple-value-bind (value found) (table-get (key-value key) map)
    (if found value (panic "no entry found for key"))))

(defun hash-map-remove (map key)
  (let ((key (key-value key)))
    (multiple-value-bind (value found) (table-get key map)
      (when found (table-remove key map))
      (option-of-entry value found))))

(defun stored-key (map key)
  "The key of MAP that is equal to KEY: the map's own, which a program can
tell from KEY when its `==` does not look at everything."
  (if (hash-table-p map)
      (loop for mine being the hash-keys of map
            when (rust-equal mine key) return mine)
      (sorted-stored-key map key)))

(defun hash-map-get-key-value (map key)
  (let ((key (key-value key)))
    (multiple-value-bind (value found) (table-get key map)
      (if found (some (vector (stored-key map key) value)) :none))))

(defun hash-map-remove-entry (map key)
  (let ((entry (hash-map-get-key-value map key)))
    (when (some-p entry) (table-remove (key-value key) map))
    entry))

(defun hash-map-entries (map) (table-entries map))

(defun hash-map-iter (map)
  "The entries of MAP as (key, value) tuples, as they are when this is called."
  (table-iter map (table-entries map)))

(defun hash-map-iter-mut (map)
  "The entries of MAP, each value as a locative to where the map keeps it."
  (table-iter map (loop for key in (table-keys map)
                        collect (let ((key key))
                                  (vector key (locative (table-get key map)))))))

(defun hash-map-keys (map)
  (table-iter map (table-keys map)))

(defun hash-map-values (map)
  (table-iter map (table-values map)))

(defun hash-map-values-mut (map)
  (table-iter map (loop for key in (table-keys map)
                        collect (let ((key key)) (locative (table-get key map))))))

(defun hash-map-drain (map)
  (prog1 (hash-map-iter map) (table-clear map)))

(defun hash-map-clear (map) (table-clear map))

(defun hash-map-extend (map entries &optional how value-first)
  "extend. With HOW, which says how the map is dropped (see DROP-AS): the map
keeps the key it has, so the one that came is dropped, and then the value that
gives way to the one it came with. With VALUE-FIRST, the value goes first."
  (do-iter (entry entries)
    (let ((key (aref entry 0)))
      (when how
        (multiple-value-bind (old found) (table-get key map)
          (when found
            (when value-first (drop-as old (third how)))
            (drop-as key (second how))
            (unless value-first (drop-as old (third how))))))
      (setf (table-get key map) (aref entry 1))))
  nil)

(defun iter-collect-map (entries &optional how)
  "What `collect` and `from` make a HashMap of: see HASH-MAP-EXTEND."
  (let ((map (make-hash-map)))
    (hash-map-extend map entries how)
    map))

(defun hash-map-retain (map keep by-locative &optional how)
  "retain: KEEP is asked about each key and the `&mut` to its value. With
HOW, which says how the map is dropped, what is not kept is dropped."
  (declare (type function keep))
  (dolist (entry (table-entries map))
    (let ((key (aref entry 0)))
      (unless (funcall keep key (if by-locative (locative (table-get key map)) (aref entry 1)))
        (when how
          (drop-as key (second how))
          (drop-as (table-get key map) (third how)))
        (table-remove key map))))
  nil)

;;; map.entry(key): the place in the map where KEY is, or would be

(defstruct (map-entry (:constructor make-map-entry (map key)) (:copier nil))
  map key)

(defun entry-key (entry)
  "Entry::key: the key that the map has, where it has one that is equal to the
one the entry was made with; and that one, where it has none."
  (let ((map (map-entry-map entry)) (key (map-entry-key entry)))
    (if (nth-value 1 (table-get key map))
        (stored-key map key)
        key)))

(defun entry-or-insert-with (entry make by-locative &optional key-how)
  "Entry::or_insert_with: put what MAKE returns under the key if nothing is
there. => the `&mut` to what is there now. Where something is there, the map
has a key of its own: the one the entry was given is dropped, as KEY-HOW says."
  (declare (type function make))
  (let ((map (map-entry-map entry)) (key (map-entry-key entry)))
    (multiple-value-bind (value found) (table-get key map)
      (cond ((not found)
             (setf value (funcall make)
                   (table-get key map) value))
            (key-how (drop-as key key-how)))
      (if by-locative (locative (table-get key map)) value))))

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
    (multiple-value-bind (value found) (table-get key map)
      (when found
        (funcall change (if by-locative (locative (table-get key map)) value)))))
  entry)

;;; ------------------------------------------------------------------
;;; HashSet<T> and BTreeSet<T>

(defun hash-set-insert (set item)
  "insert => was it new? One that is there already stays."
  (cond ((nth-value 1 (table-get item set)) nil)
        (t (setf (table-get item set) item) t)))

(defun hash-set-replace (set item)
  "replace: ITEM goes in, in place of its equal. => the one it replaced"
  (multiple-value-bind (old found) (table-get item set)
    (when found (table-remove item set))
    (setf (table-get item set) item)
    (option-of-entry old found)))

(defun hash-set-remove (set item)
  (table-remove (key-value item) set))

(defun hash-set-take (set item)
  (hash-map-remove set item))

(defun hash-set-extend (set items &optional how)
  (do-iter (item items)
    (unless (hash-set-insert set item)
      (drop-as item how)))              ; the set has one like it
  nil)

(defun iter-collect-set (items &optional how)
  "What `collect` and `from` make a HashSet of. HOW: how an element is dropped."
  (let ((set (make-hash-set)))
    (hash-set-extend set items how)
    set))

(defun hash-set-retain (set keep &optional how)
  (declare (type function keep))
  (dolist (item (table-keys set))
    (unless (funcall keep item)
      (table-remove item set)
      (drop-as item how)))
  nil)

(defun hash-set-drain (set)
  (prog1 (hash-map-keys set) (table-clear set)))

(defun lacking (items set)
  "Those of ITEMS that SET has none like."
  (loop for item in items
        unless (nth-value 1 (table-get item set)) collect item))

(defun both-of (set items more)
  "An iterator over ITEMS and MORE, which are of two sets like SET and have
nothing in common: the one and then the other, or all in their order where
SET keeps one."
  (list-iter (if (hash-table-p set)
                 (nconc items more)
                 (merge 'list items more #'rust-less))))

(defun hash-set-union (a b)
  "The elements of A, and those of B that A lacks."
  (both-of a (table-keys a) (lacking (table-keys b) a)))

(defun hash-set-difference (a b)
  (list-iter (lacking (table-keys a) b)))

(defun hash-set-intersection (a b)
  (list-iter (loop for item in (table-keys a)
                   when (nth-value 1 (table-get item b)) collect item)))

(defun hash-set-symmetric-difference (a b)
  (both-of a (lacking (table-keys a) b) (lacking (table-keys b) a)))

(defun hash-set-subset-p (a b)
  (null (lacking (table-keys a) b)))

(defun hash-set-disjoint-p (a b)
  (loop for item in (table-keys a)
        never (nth-value 1 (table-get item b))))

(defun table-append (table other &optional how)
  "BTreeMap::append and BTreeSet::append: what OTHER has goes into TABLE, and
OTHER is left with nothing. Where both have a key, TABLE keeps its own, with
the value that OTHER had for it. HOW: how the map is dropped, or the element
of a set, for what gives way."
  (if (table-set-p table)
      (hash-set-extend table (list-iter (table-keys other)) how)
      ;; (the value that gives way goes before the key that came with the other)
      (hash-map-extend table (list-iter (table-entries other)) how t))
  (table-clear other))

;;; ------------------------------------------------------------------
;;; What the runtime does with any value, done with a hash table. (A
;;; SORTED-MAP sees to its own: see rt-collections.lisp.)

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

(flet ((map-writer (map type stream indent)
         (destructuring-bind (key-type value-type) (cddr type)
           (write-items stream indent "{" "}"
                        (loop for entry in (table-entries map)
                              collect (let ((key (aref entry 0)) (value (aref entry 1)))
                                        (cons nil (lambda (stream indent)
                                                    (write-debug key key-type stream indent)
                                                    (write-string ": " stream)
                                                    (write-debug value value-type stream indent))))))))
       (set-writer (set type stream indent)
         (write-items stream indent "{" "}"
                      (loop for item in (table-keys set)
                            collect (debug-item item (third type))))))
  (setf (get 'hash-map 'debug-writer) #'map-writer
        (get 'btree-map 'debug-writer) #'map-writer
        (get 'hash-set 'debug-writer) #'set-writer
        (get 'btree-set 'debug-writer) #'set-writer))
