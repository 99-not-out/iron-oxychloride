;;;; builtins-hash.lisp -- the maps and sets of std::collections: what a call
;;;; of each of their functions becomes. rt-hash.lisp does the work.
;;;;
;;;; `HashMap<K, V, S>` is (:std hash-map K V S), and at run time a Lisp hash
;;;; table: under RUST-EQUAL, or under the `==` and the `hash` of K where it has
;;;; its own, and hashing with what its S builds where that is no RandomState
;;;; (TABLE-FUNCTIONS, in gen-hash.lisp). `HashSet<T, S>` is (:std hash-set T S):
;;;; a table that holds each element under itself. `BTreeMap<K, V>` is (:std btree-map K V) and
;;;; `BTreeSet<T>` is (:std btree-set T): at run time each is a SORTED-MAP,
;;;; which keeps its keys in order (rt-collections.lisp). What `map.entry(key)`
;;;; gives is an enum that is declared in Rust, hash_map.rs and btree_map.rs,
;;;; and what its variants hold (:std occupied-entry K V) and (:std vacant-entry
;;;; K V), or of a BTreeMap (:std ordered-occupied-entry K V) and so on: at run
;;;; time a MAP-ENTRY, whichever it is.

(in-package :clrust.compiler)

(defun std-kind-p (ty kind)
  (let ((ty (prune ty)))
    (and (eq (type-head ty) :std) (eq (second ty) kind))))

(defun hash-map-type-p (ty) (std-kind-p ty 'hash-map))
(defun hash-set-type-p (ty) (std-kind-p ty 'hash-set))
(defun btree-map-type-p (ty) (std-kind-p ty 'btree-map))
(defun btree-set-type-p (ty) (std-kind-p ty 'btree-set))

(defun map-type-p (ty)
  "Is TY a HashMap or a BTreeMap?"
  (or (hash-map-type-p ty) (btree-map-type-p ty)))

(defun set-type-p (ty)
  "Is TY a HashSet or a BTreeSet?"
  (or (hash-set-type-p ty) (btree-set-type-p ty)))

(defun hash-table-type-p (ty)
  "Is TY a HashMap or a HashSet? What hashes its keys is the last of its type
arguments."
  (or (hash-map-type-p ty) (hash-set-type-p ty)))

(defun collector-of (ty)
  "The runtime function that makes a map or a set of the type TY of what an
iterator gives."
  (ecase (second (prune ty))
    (hash-map 'iter-collect-map)
    (hash-set 'iter-collect-set)
    (btree-map 'iter-collect-sorted-map)
    (btree-set 'iter-collect-sorted-set)))

(defun key-order (ty)
  "A form for the order that a BTreeMap or a BTreeSet of the type TY keeps its
keys in, which it is handed when it is made (docs/adr/0022): the `cmp` of
their type. NIL where that type is all the library's, and RUST-COMPARE is its
order; and for a map or a set that keeps no order."
  (let ((ty (prune ty)))
    (and (or (btree-map-type-p ty) (btree-set-type-p ty))
         (key-order-fn (third ty)))))

(defun key-functions (ty)
  "Forms for what a map or a set of the type TY is handed about its keys when
it is made, after everything else (docs/adr/0022): the order that a BTreeMap
or a BTreeSet keeps them in; and for a HashMap or a HashSet what
TABLE-FUNCTIONS says. None where the type of the keys is all the library's, and
what the runtime does going by the value is what it means."
  (let ((ty (prune ty)))
    (if (or (hash-map-type-p ty) (hash-set-type-p ty))
        (table-functions ty)
        (own-orders (key-order ty)))))

(defun collect-form (ty items)
  "The form that makes a map or a set of the type TY of what the iterator that
the form ITEMS computes gives. What gives way on the way in to something that
is equal to it is dropped: the form says how. And the map or the set is told
of its keys what one that is made empty is told (KEY-FUNCTIONS)."
  (let* ((ty (prune ty))
         (dropped (if (map-type-p ty) ty (third ty)))
         (how (and (needs-drop-p dropped) `',(drop-descriptor dropped)))
         (keyed (key-functions ty)))
    `(,(collector-of ty) ,items
      ,@(cond (keyed (cons how keyed))
              (how (list how))))))

;;; ------------------------------------------------------------------
;;; Methods
;;;
;;; They are declared in src/library/std/collections/hash_map.rs, hash_set.rs,
;;; btree_map.rs and btree_set.rs. Here is what a call of one becomes, where
;;; that is not a call of the function of the runtime's that the declaration
;;; names.
;;;
;;; A map or a set is asked for a key with a reference to what its keys lend
;;; themselves as, `K: Borrow<Q>`: a `&str` for a String, and also for an
;;; `Rc<str>`. The functions that it finds its keys by take either (KEY-BEHIND,
;;; in gen-compare.lisp), so it is handed over as it is.

(defmacro defkeyed (name kinds types lambda-list &body body)
  "What a call becomes of the method NAME of each of KINDS, of :HASH-MAP,
:HASH-SET, :BTREE-MAP and :BTREE-SET, and of :HASH-ENTRY and :BTREE-ENTRY,
which `entry` gives of either kind of map, and of :OCCUPIED and :VACANT, what
the variants of those hold. The rest is as DEFEMIT has it."
  `(defemit ,(loop for kind in kinds
                   append (loop for type in (ecase kind
                                              (:hash-map '("hash_map::HashMap"))
                                              (:hash-set '("hash_set::HashSet"))
                                              (:btree-map '("btree_map::BTreeMap"))
                                              (:btree-set '("btree_set::BTreeSet"))
                                              (:hash-entry '("hash_map::Entry"))
                                              (:btree-entry '("btree_map::Entry"))
                                              (:occupied '("hash_map::OccupiedEntry"
                                                           "btree_map::OccupiedEntry"))
                                              (:vacant '("hash_map::VacantEntry"
                                                         "btree_map::VacantEntry")))
                                collect (format nil "std::collections::~A::~A" type name)))
       ,types ,lambda-list
     ,@body))

(defun lent-in-place-p (type)
  "Is a `&mut` to a value of the type TYPE that is in a map a locative into
the table, and not the value itself?"
  (not (container-type-p type)))

(defun told-how-to-drop (type)
  "What a function of the runtime's that may throw values of the type TYPE
away is handed last: how each is dropped. Nothing where none has to be."
  (when (needs-drop-p type) `(',(drop-descriptor type))))

(defkeyed "new" (:hash-map) ((map "Self")) () (hash-table-form 'make-hash-map map))
(defkeyed "new" (:hash-set) ((set "Self")) () (hash-table-form 'make-hash-set set))
(defkeyed "new" (:btree-map) ((map "Self")) () `(make-btree-map ,@(own-orders (key-order map))))
(defkeyed "new" (:btree-set) ((set "Self")) () `(make-btree-set ,@(own-orders (key-order set))))
(defkeyed "with_capacity" (:hash-map) ((map "Self")) (n) (hash-table-form 'make-hash-map map n))
(defkeyed "with_capacity" (:hash-set) ((set "Self")) (n) (hash-table-form 'make-hash-set set n))

;;; and by a `BuildHasher` that is given

(defkeyed "with_hasher" (:hash-map) ((map "Self")) (builder)
  (hash-table-form 'make-hash-map map nil builder))
(defkeyed "with_hasher" (:hash-set) ((set "Self")) (builder)
  (hash-table-form 'make-hash-set set nil builder))
(defkeyed "with_capacity_and_hasher" (:hash-map) ((map "Self")) (n builder)
  (hash-table-form 'make-hash-map map n builder))
(defkeyed "with_capacity_and_hasher" (:hash-set) ((set "Self")) (n builder)
  (hash-table-form 'make-hash-set set n builder))
(defkeyed "hasher" (:hash-map :hash-set) ((s "S")) (m)
  (if (eq (prune s) :random-state)
      `(progn ,m :random-state)
      `(table-builder ,m)))

(defemit "std::hash::BuildHasher::build_hasher" ((state "Self")) (builder)
  (built-hasher-form builder state))
(defemit "std::hash::BuildHasher::hash_one" ((state "Self") (key "T")) (builder x)
  (let ((hasher (gensym "HASHER")) (value (gensym "VALUE")))
    `(let ((,hasher ,(built-hasher-form builder state)) (,value ,x))
       ,(held-hash-form value key hasher)
       (hasher-finish ,hasher))))

(defkeyed "len" (:hash-map :hash-set) () (m) `(hash-table-count ,m))
(defkeyed "is_empty" (:hash-map :hash-set) () (m) `(zerop (hash-table-count ,m)))
(defkeyed "is_empty" (:btree-map :btree-set) () (m) `(zerop (sorted-count ,m)))

(defkeyed "clear" (:hash-map :hash-set :btree-map :btree-set) ((all "Self")) (m)
  (dropping-call all 'hash-map-clear 'hash-map-clear-dropping m))

;;; a map

(defkeyed "insert" (:hash-map :btree-map) ((k "K")) (m key value)
  (dropping-call k 'hash-map-insert 'hash-map-insert-dropping m key value))
(defkeyed "remove" (:hash-map :btree-map) ((k "K")) (m key)
  (dropping-call k 'hash-map-remove 'hash-map-remove-dropping m key))
(defkeyed "get_mut" (:hash-map :btree-map) ((v "V")) (m key)
  (if (lent-in-place-p v) `(hash-map-get-mut ,m ,key) `(hash-map-get ,m ,key)))
(defkeyed "values_mut" (:hash-map :btree-map) ((v "V")) (m)
  (if (lent-in-place-p v) `(hash-map-values-mut ,m) `(hash-map-values ,m)))
(defkeyed "iter_mut" (:hash-map :btree-map) ((v "V")) (m)
  (if (lent-in-place-p v) `(hash-map-iter-mut ,m) `(hash-map-iter ,m)))
(defkeyed "retain" (:hash-map :btree-map) ((map "Self") (v "V")) (m keep)
  `(hash-map-retain ,m ,keep ,(lent-in-place-p v) ,@(told-how-to-drop map)))

(defkeyed "extract_if" (:hash-map) ((v "V")) (m passes)
  `(table-extract-if ,m nil ,passes ,(lent-in-place-p v)))
(defkeyed "extract_if" (:hash-set) () (s passes) `(table-extract-if ,s nil ,passes))
(defkeyed "extract_if" (:btree-map) ((v "V")) (m bounds passes)
  `(table-extract-if ,m ,bounds ,passes ,(lent-in-place-p v)))
(defkeyed "extract_if" (:btree-set) () (s bounds passes) `(table-extract-if ,s ,bounds ,passes))
(defkeyed "shrink_to" (:hash-map :hash-set) () (m least) `(progn ,m ,least nil))
(defkeyed "try_reserve" (:hash-map :hash-set) () (m more) `(progn ,m ,more (ok nil)))
(defkeyed "get_disjoint_mut" (:hash-map) ((v "V")) (m keys)
  `(table-get-disjoint ,m ,keys ,(lent-in-place-p v)))

(defkeyed "range_mut" (:btree-map) ((v "V")) (m bounds)
  `(sorted-range ,m ,bounds ,(lent-in-place-p v)))
(defkeyed "append" (:btree-map) ((map "Self")) (m other)
  `(table-append ,m ,other ,@(told-how-to-drop map)))

;;; a set

(defkeyed "insert" (:hash-set :btree-set) ((elt "T")) (s x)
  (dropping-call elt 'hash-set-insert 'hash-set-insert-dropping s x))
(defkeyed "remove" (:hash-set :btree-set) ((elt "T")) (s x)
  (dropping-call elt 'hash-set-remove 'hash-set-remove-dropping s x))
(defkeyed "retain" (:hash-set :btree-set) ((elt "T")) (s keep)
  `(hash-set-retain ,s ,keep ,@(told-how-to-drop elt)))
(defkeyed "is_superset" (:hash-set :btree-set) () (mine theirs)
  `(let ((mine ,mine)) (hash-set-subset-p ,theirs mine)))
(defkeyed "append" (:btree-set) ((elt "T")) (s other)
  `(table-append ,s ,other ,@(told-how-to-drop elt)))

;;; either end of what is kept in order

(defkeyed "first_key_value" (:btree-map) () (m) `(sorted-end-entry ,m nil))
(defkeyed "last_key_value" (:btree-map) () (m) `(sorted-end-entry ,m t))
(defkeyed "first" (:btree-set) () (s) `(sorted-end-entry ,s nil))
(defkeyed "last" (:btree-set) () (s) `(sorted-end-entry ,s t))
(defkeyed "pop_first" (:btree-map :btree-set) () (m) `(sorted-pop ,m nil))
(defkeyed "pop_last" (:btree-map :btree-set) () (m) `(sorted-pop ,m t))

;; (a Lisp hash table grows as it needs to)
(defkeyed "reserve" (:hash-map :hash-set) () (m n) `(progn ,m ,n nil))
(defkeyed "shrink_to_fit" (:hash-map :hash-set) () (m) `(progn ,m nil))

;;; what `map.entry(key)` gives

(defkeyed "or_insert" (:hash-entry :btree-entry) ((k "K") (v "V")) (e value)
  `(entry-or-insert ,e ,value ,(lent-in-place-p v) ',(drop-descriptor v) ',(drop-descriptor k)))
(defkeyed "or_insert_with" (:hash-entry :btree-entry) ((k "K") (v "V")) (e make)
  `(entry-or-insert-with ,e ,make ,(lent-in-place-p v) ',(drop-descriptor k)))
(defkeyed "or_insert_with_key" (:hash-entry :btree-entry) ((k "K") (v "V")) (e make)
  `(let ((entry ,e) (make ,make))
     (entry-or-insert-with entry (lambda () (funcall make (map-entry-key entry)))
                           ,(lent-in-place-p v) ',(drop-descriptor k))))
(defkeyed "or_default" (:hash-entry :btree-entry) ((k "K") (v "V")) (e)
  `(entry-or-insert-with ,e (lambda () ,(default-form v)) ,(lent-in-place-p v)
                         ',(drop-descriptor k)))
(defkeyed "and_modify" (:hash-entry :btree-entry) ((v "V")) (e change)
  `(entry-and-modify ,e ,change ,(lent-in-place-p v)))
(defkeyed "insert_entry" (:hash-entry :btree-entry :vacant) ((v "V")) (e value)
  `(entry-insert-entry ,e ,value ',(drop-descriptor v)))

(defkeyed "get" (:occupied) () (e) `(entry-value-there ,e nil))
(defkeyed "get_mut" (:occupied) ((v "V")) (e) `(entry-value-there ,e ,(lent-in-place-p v)))
(defkeyed "into_mut" (:occupied) ((v "V")) (e) `(entry-value-there ,e ,(lent-in-place-p v)))
(defkeyed "insert" (:vacant) ((v "V")) (e value) `(entry-fill ,e ,value ,(lent-in-place-p v)))
(defkeyed "first_entry" (:btree-map) () (m) `(sorted-end-occupied ,m nil))
(defkeyed "last_entry" (:btree-map) () (m) `(sorted-end-occupied ,m t))

(defun set-operator (op)
  "The runtime function behind OP between two HashSets, or two BTreeSets,
`&a | &b`: it gives an iterator over the elements that the new set is made of."
  (case op
    (:bit-or 'hash-set-union)
    (:bit-and 'hash-set-intersection)
    (:bit-xor 'hash-set-symmetric-difference)
    (:sub 'hash-set-difference)))

;;; ------------------------------------------------------------------
;;; DefaultHasher

;;; A hasher is at run time a DEFAULT-HASHER, or a struct or an enum of the
;;; program's that has an `impl Hasher`, and what the runtime feeds one with
;;; takes either (HASHER-WRITE-INT). So a `dyn Hasher`, or an `impl Hasher`, is
;;; the hasher itself, as a `dyn Write` is the writer (builtins-io.lisp):
;;; nothing has to say which type's `write` is meant.

(defun hasher-object-type-p (ty)
  "Is TY a `dyn Hasher` or an `impl Hasher`: a trait object that is, at run
time, the hasher itself?"
  (let ((ty (prune ty)))
    (and (eq (type-head ty) :dyn)
         (second ty)
         (every (lambda (sym) (eq (get sym 'trait) (std-trait "Hasher"))) (second ty)))))

;;; What a hasher is given by the trait Hasher, where it says nothing of its
;;; own: each method feeds it bytes, but for `finish`, which gives the number
;;; that they make.
(defun hasher-form (state type)
  "STATE computes a `&mut` to a hasher of the type TYPE: => a form for the
hasher, or for the place that it is in where that is what a function of its
`impl` is lent."
  (let ((ty (prune type)))
    (loop while (or (ref-type-p ty) (eq (type-head ty) :box))
          do (setf ty (prune (if (ref-type-p ty) (third ty) (second ty)))))
    (if (container-type-p ty)
        (values (behind-form state (list :ref t type)))
        state)))

(defun fed-form (state type n fed)
  "A form that feeds N, a number of the type FED, to the hasher that STATE is
a `&mut` to, one of the type TYPE."
  `(hasher-feed ,(hasher-form state type) ,n ,fed))

(macrolet ((feeding (&rest types)
             `(progn
                ,@(loop for fed in types
                        collect `(defemit ,(format nil "std::hash::Hasher::write_~(~A~)" fed)
                                     ((type "Self")) (state n)
                                   (fed-form state type n ,fed))))))
  (feeding :u8 :u16 :u32 :u64 :u128 :usize :i8 :i16 :i32 :i64 :i128 :isize))

;;; ------------------------------------------------------------------
;;; Looping over one

(defun hash-iteration (ty)
  "What looping over a value of the type TY yields, when TY is a HashMap or
a HashSet, or a reference to one: `for (key, value) in &map`. Otherwise NIL.
\(And when it is the Receiver of a channel: what was sent. And when it is
another of the collections: see builtins-collections.lisp.)"
  (let* ((ty (prune ty))
         (ref (ref-type-p ty))
         (inner (if ref (prune (third ty)) ty)))
    (flet ((lent (part) (if ref (list :ref nil part) part)))
      (cond ((queue-iteration ty))
            ((map-type-p inner)
             (destructuring-bind (k v &optional hasher) (cddr inner)
               (declare (ignore hasher))
               (list :tuple (lent k) (if ref (list :ref (second ty) v) v))))
            ((set-type-p inner) (lent (third inner)))
            ((std-kind-p inner 'receiver) (third inner))))))

(defun hash-iter-form (form ty)
  "FORM computes a value of the type TY, which HASH-ITERATION knows how to
loop over. => a form for the iterator"
  (let* ((ty (prune ty))
         (ref (ref-type-p ty))
         (inner (if ref (prune (third ty)) ty)))
    (cond ((std-kind-p inner 'receiver) `(receiver-iter ,form))
          ((row-like-p inner) (queue-iter-form form ty))
          ((set-type-p inner) `(hash-map-keys ,form))
          ;; `for (key, value) in &mut map`, where a `&mut V` is a locative
          ((and ref (second ty) (not (container-type-p (fourth inner))))
           `(hash-map-iter-mut ,form))
          (t `(hash-map-iter ,form)))))
