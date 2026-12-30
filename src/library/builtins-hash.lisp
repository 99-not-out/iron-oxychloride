;;;; builtins-hash.lisp -- the maps and sets of std::collections: what can be
;;;; done with each, for the checker and for codegen. rt-hash.lisp does it.
;;;;
;;;; `HashMap<K, V>` is (:std hash-map K V), and at run time a Lisp hash table:
;;;; under RUST-EQUAL, or under the `==` and the `hash` of K where it has its
;;;; own (KEY-HASHING, in gen-hash.lisp). `HashSet<T>` is (:std hash-set T): a
;;;; table that holds each element under itself. `BTreeMap<K, V>` is (:std btree-map K V) and
;;;; `BTreeSet<T>` is (:std btree-set T): at run time each is a SORTED-MAP,
;;;; which keeps its keys in order (rt-collections.lisp). What `map.entry(key)`
;;;; gives, of either kind of map, is (:std map-entry K V).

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
or a BTreeSet keeps them in; and for a HashMap or a HashSet the `==` and the
`hash` of their type. None where that type is all the library's, and what the
runtime does going by the value is what it means."
  (let ((ty (prune ty)))
    (if (or (hash-map-type-p ty) (hash-set-type-p ty))
        (key-hashing (third ty))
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
;;; What a map is asked about

(defun borrows-as-p (key given)
  "Can a key of the type KEY be looked up by a reference to a GIVEN, as a
`String` can by a `&str`? (`K: Borrow<Q>`, for the cases the library has.)"
  (let ((key (prune key)) (given (prune given)))
    (or (and (eq key :string) (eq given :str))
        (and (eq key :path-buf) (eq given :path))
        (and (eq key :os-string) (eq given :os-str))
        (and (eq (type-head key) :vec)
             (member (type-head given) '(:slice :array))
             (unify (second key) (second given)))
        ;; (where a generic body is checked as written: what a bound says
        ;; that the key lends, `K: Borrow<Q>`)
        (and *as-written*
             (std-trait "Borrow")
             (promised-p key (std-trait "Borrow") (list given))))))

(defun check-key-argument (arg key)
  "ARG is what a map with keys of the type KEY is asked about: `&K`, or a
reference to what a K lends itself as. Either way it is handed over as what
is behind its references and its Rcs, an `&Rc<K>` as the K: the functions
that a map finds its keys by take a key so (KEY-BEHIND, in gen-compare.lisp)."
  (let* ((actual (check-expr arg nil (list :ref nil key)))
         (given (peel actual))
         (wanted (peel key)))
    (unless (or (borrows-as-p wanted given) (unify given wanted))
      (type-mismatch arg (list :ref nil key) actual))
    (unless (info arg :coerce) (note-value-behind arg actual))))

;;; ------------------------------------------------------------------
;;; Methods

(defun keyed-method (method key sorted name &key hashed ordered looked-up)
  "METHOD, the method NAME of a map or a set whose keys are of the type KEY,
asking of the keys what the library has it ask (ASKING). One that hashes its
keys has the methods named in HASHED in an impl block for keys that are Eq
and Hash. One that keeps them in order (SORTED) asks Ord in a `where` of
each method named in ORDERED or in LOOKED-UP; and those of LOOKED-UP, which
are given a key to look for, ask it of what they are given as well."
  (flet ((named-in (names) (member name names :test #'string=)))
    (cond ((null method) nil)
          ((not sorted)
           (if (named-in hashed)
               (asking method :impl (list key "Eq") (list key "Hash"))
               method))
          ((named-in looked-up)
           (asking (asking method :method (list key "Ord")) :argument (list key "Ord")))
          ((named-in ordered) (asking method :method (list key "Ord")))
          (t method))))

(defun hash-map-method (ty name)
  "The methods of a HashMap; and of a BTreeMap, which has some of its own:
each asking of the keys what the library's asks."
  (keyed-method (map-method-of ty name) (third ty) (eq (second ty) 'btree-map) name
                :hashed '("insert" "get" "get_mut" "get_key_value" "contains_key" "remove"
                          "remove_entry" "entry" "reserve" "shrink_to_fit")
                :ordered '("insert" "entry" "first_key_value" "last_key_value" "pop_first"
                           "pop_last" "append" "retain" "range" "range_mut")
                :looked-up '("get" "get_mut" "get_key_value" "contains_key" "remove"
                             "remove_entry" "split_off")))

(defun map-method-of (ty name)
  "What a HashMap or a BTreeMap does under NAME: see HASH-MAP-METHOD."
  (destructuring-bind (k v) (cddr ty)
    (let* ((sorted (eq (second ty) 'btree-map))
           (count (if sorted 'sorted-count 'hash-table-count))
           (key (list :key k))
           (kref (list :ref nil k))
           (vref (list :ref nil v))
           (vmut (list :ref t v))
           (entry (list :option (list :tuple kref vref))))
      (flet ((by-locative ()
               ;; is a `&mut V` a locative into the table, rather than the value itself?
               (not (container-type-p v)))
             (how ()
               (when (needs-drop-p ty) `(',(drop-descriptor ty)))))
        (string-case name
          ("len" (builtin :ref nil :usize (m) `(,count ,m)))
          ("is_empty" (builtin :ref nil :bool (m) `(zerop (,count ,m))))
          ;; what a map that keeps its keys in order can be asked
          ("first_key_value" (and sorted (rt :ref nil entry 'sorted-end-entry nil)))
          ("last_key_value" (and sorted (rt :ref nil entry 'sorted-end-entry t)))
          ("pop_first" (and sorted (rt :mut nil (list :option (list :tuple k v)) 'sorted-pop nil)))
          ("pop_last" (and sorted (rt :mut nil (list :option (list :tuple k v)) 'sorted-pop t)))
          ("range" (and sorted
                        (rt :ref (list (list :key-range k)) (list :iter (list :tuple kref vref))
                            'sorted-range)))
          ("range_mut" (and sorted
                            (builtin :mut (list (list :key-range k)) (list :iter (list :tuple kref vmut))
                                (m bounds)
                              `(sorted-range ,m ,bounds ,(by-locative)))))
          ("split_off" (and sorted (rt :mut (list key) ty 'sorted-split-off)))
          ("append" (and sorted
                         (builtin :mut (list (list :ref t ty)) :unit (m other)
                           `(table-append ,m ,other ,@(how)))))
          ("insert" (rt-dropping k :mut (list k v) (list :option v)
                                 'hash-map-insert 'hash-map-insert-dropping))
          ("get" (rt :ref (list key) (list :option vref) 'hash-map-get))
          ("get_mut" (builtin :mut (list key) (list :option vmut) (m key)
                       (if (by-locative) `(hash-map-get-mut ,m ,key) `(hash-map-get ,m ,key))))
          ("get_key_value" (rt :ref (list key) (list :option (list :tuple kref vref))
                               'hash-map-get-key-value))
          ("contains_key" (rt :ref (list key) :bool 'hash-map-contains-key))
          ("remove" (rt-dropping k :mut (list key) (list :option v)
                                 'hash-map-remove 'hash-map-remove-dropping))
          ("remove_entry" (rt :mut (list key) (list :option (list :tuple k v))
                              'hash-map-remove-entry))
          ("entry" (rt :mut (list k) (list :std 'map-entry k v) 'make-map-entry))
          ("clear" (rt-dropping ty :mut nil :unit 'hash-map-clear 'hash-map-clear-dropping))
          ("keys" (rt :ref nil (list :iter kref) 'hash-map-keys))
          ("values" (rt :ref nil (list :iter vref) 'hash-map-values))
          ("values_mut" (builtin :mut nil (list :iter vmut) (m)
                          (if (by-locative) `(hash-map-values-mut ,m) `(hash-map-values ,m))))
          ("iter" (rt :ref nil (list :iter (list :tuple kref vref)) 'hash-map-iter))
          ("iter_mut" (builtin :mut nil (list :iter (list :tuple kref vmut)) (m)
                        (if (by-locative) `(hash-map-iter-mut ,m) `(hash-map-iter ,m))))
          ("into_iter" (rt :value nil (list :iter (list :tuple k v)) 'hash-map-iter))
          ("into_keys" (rt :value nil (list :iter k) 'hash-map-keys))
          ("into_values" (rt :value nil (list :iter v) 'hash-map-values))
          ("drain" (and (not sorted) (rt :mut nil (list :iter (list :tuple k v)) 'hash-map-drain)))
          ("extend" (extend-method ty (list :tuple k v)
                                   (lambda (m entries) `(hash-map-extend ,m ,entries ,@(how)))))
          ("retain" (builtin :mut (list (list :fn (list kref vmut) :bool)) :unit (m keep)
                      `(hash-map-retain ,m ,keep ,(by-locative) ,@(how))))
          ;; a Lisp hash table grows as it needs to
          ("reserve" (and (not sorted) (builtin :mut (list :usize) :unit (m n) `(progn ,m ,n nil))))
          ("shrink_to_fit" (and (not sorted) (builtin :mut nil :unit (m) `(progn ,m nil)))))))))

(defun map-entry-method (ty name)
  "The methods of what `map.entry(key)` gives."
  (destructuring-bind (k v) (cddr ty)
    (let ((vmut (list :ref t v)))
      (flet ((by-locative () (not (container-type-p v))))
        (string-case name
          ("or_insert" (builtin :value (list v) vmut (e value)
                         `(entry-or-insert ,e ,value ,(by-locative)
                                           ',(drop-descriptor v) ',(drop-descriptor k))))
          ("or_insert_with" (builtin :value (list (list :fn nil v)) vmut (e make)
                              `(entry-or-insert-with ,e ,make ,(by-locative) ',(drop-descriptor k))))
          ("or_insert_with_key"
           (builtin :value (list (list :fn (list (list :ref nil k)) v)) vmut (e make)
             `(let ((entry ,e) (make ,make))
                (entry-or-insert-with entry (lambda () (funcall make (map-entry-key entry)))
                                      ,(by-locative) ',(drop-descriptor k)))))
          ("or_default"                 ; (in an `impl<K, V: Default> Entry<K, V>`)
           (asking (builtin :value nil vmut (e)
                     (unless (has-default-p v)
                       (rust-error nil "`.or_default()` needs a value type with a `Default`, ~
                                        and `~A` has none"
                                   (type-string v)))
                     `(entry-or-insert-with ,e (lambda () ,(default-form v)) ,(by-locative)
                                            ',(drop-descriptor k)))
                   :impl (list v "Default")))
          ("and_modify" (builtin :value (list (list :fn (list vmut) :unit)) ty (e change)
                          `(entry-and-modify ,e ,change ,(by-locative))))
          ("key" (rt :ref nil (list :ref nil k) 'entry-key)))))))

(defun hash-set-method (ty name)
  "The methods of a HashSet; and of a BTreeSet, which has some of its own:
each asking of the elements what the library's asks."
  (keyed-method (set-method-of ty name) (third ty) (eq (second ty) 'btree-set) name
                :hashed '("insert" "replace" "contains" "get" "remove" "take" "union"
                          "intersection" "difference" "symmetric_difference" "is_subset"
                          "is_superset" "is_disjoint" "reserve")
                :ordered '("insert" "replace" "first" "last" "pop_first" "pop_last" "append"
                           "retain" "union" "intersection" "difference" "symmetric_difference"
                           "is_subset" "is_superset" "is_disjoint" "range")
                :looked-up '("contains" "get" "remove" "take" "split_off")))

(defun set-method-of (ty name)
  "What a HashSet or a BTreeSet does under NAME: see HASH-SET-METHOD."
  (let* ((elt (third ty))
         (sorted (eq (second ty) 'btree-set))
         (count (if sorted 'sorted-count 'hash-table-count))
         (key (list :key elt))
         (eref (list :ref nil elt))
         (other (list :ref nil ty))
         (theirs (list :iter eref)))
    (string-case name
      ("len" (builtin :ref nil :usize (s) `(,count ,s)))
      ("is_empty" (builtin :ref nil :bool (s) `(zerop (,count ,s))))
      ;; what a set that keeps its elements in order can be asked
      ("first" (and sorted (rt :ref nil (list :option eref) 'sorted-end-entry nil)))
      ("last" (and sorted (rt :ref nil (list :option eref) 'sorted-end-entry t)))
      ("pop_first" (and sorted (rt :mut nil (list :option elt) 'sorted-pop nil)))
      ("pop_last" (and sorted (rt :mut nil (list :option elt) 'sorted-pop t)))
      ("range" (and sorted (rt :ref (list (list :key-range elt)) theirs 'sorted-range)))
      ("split_off" (and sorted (rt :mut (list key) ty 'sorted-split-off)))
      ("append" (and sorted
                     (builtin :mut (list (list :ref t ty)) :unit (s other)
                       `(table-append ,s ,other
                                      ,@(when (needs-drop-p elt) `(',(drop-descriptor elt)))))))
      ("insert" (rt-dropping elt :mut (list elt) :bool 'hash-set-insert 'hash-set-insert-dropping))
      ("replace" (rt :mut (list elt) (list :option elt) 'hash-set-replace))
      ("contains" (rt :ref (list key) :bool 'hash-map-contains-key))
      ("get" (rt :ref (list key) (list :option eref) 'hash-map-get))
      ("remove" (rt-dropping elt :mut (list key) :bool 'hash-set-remove 'hash-set-remove-dropping))
      ("take" (rt :mut (list key) (list :option elt) 'hash-set-take))
      ("clear" (rt-dropping ty :mut nil :unit 'hash-map-clear 'hash-map-clear-dropping))
      ("iter" (rt :ref nil theirs 'hash-map-keys))
      ("into_iter" (rt :value nil (list :iter elt) 'hash-map-keys))
      ("drain" (and (not sorted) (rt :mut nil (list :iter elt) 'hash-set-drain)))
      ("extend" (extend-method
                 ty elt
                 (lambda (s items)
                   `(hash-set-extend ,s ,items ,@(when (needs-drop-p elt) `(',(drop-descriptor elt)))))))
      ("retain" (builtin :mut (list (list :fn (list eref) :bool)) :unit (s keep)
                  `(hash-set-retain ,s ,keep ,@(when (needs-drop-p elt) `(',(drop-descriptor elt))))))
      ("union" (rt :ref (list other) theirs 'hash-set-union))
      ("intersection" (rt :ref (list other) theirs 'hash-set-intersection))
      ("difference" (rt :ref (list other) theirs 'hash-set-difference))
      ("symmetric_difference" (rt :ref (list other) theirs 'hash-set-symmetric-difference))
      ("is_subset" (rt :ref (list other) :bool 'hash-set-subset-p))
      ("is_superset" (builtin :ref (list other) :bool (mine theirs)
                       `(let ((mine ,mine)) (hash-set-subset-p ,theirs mine))))
      ("is_disjoint" (rt :ref (list other) :bool 'hash-set-disjoint-p))
      ("reserve" (and (not sorted) (builtin :mut (list :usize) :unit (s n) `(progn ,s ,n nil))))
      ("shrink_to_fit" (and (not sorted) (builtin :mut nil :unit (s) `(progn ,s nil)))))))

(defun set-operator (op)
  "The runtime function behind OP between two HashSets, or two BTreeSets,
`&a | &b`: it gives an iterator over the elements that the new set is made of."
  (case op
    (:bit-or 'hash-set-union)
    (:bit-and 'hash-set-intersection)
    (:bit-xor 'hash-set-symmetric-difference)
    (:sub 'hash-set-difference)))

;;; ------------------------------------------------------------------
;;; HashMap::new() and the like

(defun hash-function (segs targs)
  "The associated function of HashMap, HashSet, BTreeMap or BTreeSet that the
path SEGS names."
  (let* ((n (length segs))
         (last (car (last segs)))
         (head (and (> n 1) (nth (- n 2) segs))))
    (flet ((fn (params ret emit) (make-bm nil params ret emit))
           (arg (i) (or (nth i targs) (fresh))))
      (cond ((equal head "DefaultHasher")
             (string-case last
               (("new" "default") (fn nil :default-hasher (lambda () '(make-default-hasher))))))
            ((member head '("HashMap" "BTreeMap") :test #'equal)
             (let* ((sorted (equal head "BTreeMap"))
                    (k (arg 0)) (v (arg 1))
                    (ty (list :std (if sorted 'btree-map 'hash-map) k v)))
               (string-case last
                 (("new" "default")
                  (fn nil ty (lambda ()
                               (if sorted
                                   `(make-btree-map ,@(own-orders (key-order ty)))
                                   (hash-table-form 'make-hash-map ty)))))
                 ("with_capacity"
                  (and (not sorted)
                       (fn (list :usize) ty (lambda (n) (hash-table-form 'make-hash-map ty n)))))
                 (("from" "from_iter")
                  (fn (list (list :into-iter (list :tuple k v))) ty
                      (lambda (entries) (collect-form ty entries)))))))
            ((member head '("HashSet" "BTreeSet") :test #'equal)
             (let* ((sorted (equal head "BTreeSet"))
                    (elt (arg 0))
                    (ty (list :std (if sorted 'btree-set 'hash-set) elt)))
               (string-case last
                 (("new" "default")
                  (fn nil ty (lambda ()
                               (if sorted
                                   `(make-btree-set ,@(own-orders (key-order ty)))
                                   (hash-table-form 'make-hash-set ty)))))
                 ("with_capacity"
                  (and (not sorted)
                       (fn (list :usize) ty (lambda (n) (hash-table-form 'make-hash-set ty n)))))
                 (("from" "from_iter")
                  (fn (list (list :into-iter elt)) ty
                      (lambda (items) (collect-form ty items)))))))))))

;;; ------------------------------------------------------------------
;;; DefaultHasher

;;; DefaultHasher is the one hasher there is. So a `dyn Hasher`, or an `impl
;;; Hasher`, is at run time the hasher itself, as a `dyn Write` is the writer
;;; (builtins-io.lisp): nothing has to say which type's `write` is meant.

(defun hasher-object-type-p (ty)
  "Is TY a `dyn Hasher` or an `impl Hasher`: a trait object that is, at run
time, the hasher itself?"
  (let ((ty (prune ty)))
    (and (eq (type-head ty) :dyn)
         (second ty)
         (every (lambda (sym) (eq (get sym 'trait) (std-trait "Hasher"))) (second ty)))))

(defun require-hasher (arg actual)
  "ARG, of the type ACTUAL, is what a `hash` is to feed: a `&mut` to a
hasher. That is a DefaultHasher or a trait object of one; or a `&mut` to
either or a Box of either, which are hashers too, and here the same object."
  (let ((actual (prune actual)))
    (unless (and (ref-type-p actual) (second actual))
      (must-unify arg (list :ref t (fresh)) actual))
    (let ((inner (peel actual)))
      (unless (hasher-object-type-p inner)
        (require-implements arg inner (std-trait "Hasher"))))
    (unless (info arg :coerce) (note-value-behind arg actual))))

(defun hasher-method (name)
  "The methods of a DefaultHasher, which are those of the trait Hasher: each
feeds it bytes, but for `finish`, which gives the number that they make."
  (flet ((feeds (type)
           (builtin :mut (list type) :unit (state n)
             (if (= (int-bits type) 128)
                 `(hasher-write-wide ,state ,n)
                 `(hasher-write-int ,state ,n ,(/ (int-bits type) 8))))))
    (string-case name
      ("finish" (rt :ref nil :u64 'hasher-finish))
      ("write" (rt :mut (list (list :ref nil (list :slice :u8))) :unit 'hasher-write-bytes))
      ("write_u8" (feeds :u8))
      ("write_u16" (feeds :u16))
      ("write_u32" (feeds :u32))
      ("write_u64" (feeds :u64))
      ("write_u128" (feeds :u128))
      ("write_usize" (feeds :usize))
      ("write_i8" (feeds :i8))
      ("write_i16" (feeds :i16))
      ("write_i32" (feeds :i32))
      ("write_i64" (feeds :i64))
      ("write_i128" (feeds :i128))
      ("write_isize" (feeds :isize)))))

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
             (destructuring-bind (k v) (cddr inner)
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
