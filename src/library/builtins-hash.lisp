;;;; builtins-hash.lisp -- the maps and sets of std::collections: what can be
;;;; done with each, for the checker and for codegen. rt-hash.lisp does it.
;;;;
;;;; `HashMap<K, V>` is (:std hash-map K V), and at run time a Lisp hash table
;;;; under RUST-EQUAL. `HashSet<T>` is (:std hash-set T): a table that holds
;;;; each element under itself. `BTreeMap<K, V>` is (:std btree-map K V) and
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

(defun collect-form (ty items)
  "The form that makes a map or a set of the type TY of what the iterator that
the form ITEMS computes gives. What gives way on the way in to something that
is equal to it is dropped: the form says how."
  (let* ((ty (prune ty))
         (dropped (if (map-type-p ty) ty (third ty))))
    `(,(collector-of ty) ,items
      ,@(when (needs-drop-p dropped) `(',(drop-descriptor dropped))))))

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
             (unify (second key) (second given))))))

(defun check-key-argument (arg key)
  "ARG is what a map with keys of the type KEY is asked about: `&K`, or a
reference to what a K lends itself as."
  (let* ((actual (check-expr arg nil (list :ref nil key)))
         (given (peel actual))
         (wanted (peel key)))
    (unless (or (borrows-as-p wanted given) (unify given wanted))
      (type-mismatch arg (list :ref nil key) actual))))

;;; ------------------------------------------------------------------
;;; Methods

(defun hash-map-method (ty name)
  "The methods of a HashMap; and of a BTreeMap, which has some of its own."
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
          ("extend" (builtin :mut (list (list :into-iter (list :tuple k v))) :unit (m entries)
                      `(hash-map-extend ,m ,entries ,@(how))))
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
          ("or_default"
           (builtin :value nil vmut (e)
             (unless (has-default-p v)
               (rust-error nil "`.or_default()` needs a value type with a `Default`, and `~A` has none"
                           (type-string v)))
             `(entry-or-insert-with ,e (lambda () ,(default-form v)) ,(by-locative)
                                    ',(drop-descriptor k))))
          ("and_modify" (builtin :value (list (list :fn (list vmut) :unit)) ty (e change)
                          `(entry-and-modify ,e ,change ,(by-locative))))
          ("key" (rt :ref nil (list :ref nil k) 'entry-key)))))))

(defun hash-set-method (ty name)
  "The methods of a HashSet; and of a BTreeSet, which has some of its own."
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
      ("extend" (builtin :mut (list (list :into-iter elt)) :unit (s items)
                  `(hash-set-extend ,s ,items ,@(when (needs-drop-p elt) `(',(drop-descriptor elt))))))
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
      (cond ((member head '("HashMap" "BTreeMap") :test #'equal)
             (let* ((sorted (equal head "BTreeMap"))
                    (k (arg 0)) (v (arg 1))
                    (ty (list :std (if sorted 'btree-map 'hash-map) k v)))
               (string-case last
                 (("new" "default")
                  (fn nil ty (lambda () (if sorted '(make-btree-map) '(make-hash-map)))))
                 ("with_capacity"
                  (and (not sorted) (fn (list :usize) ty (lambda (n) `(make-hash-map ,n)))))
                 (("from" "from_iter")
                  (fn (list (list :into-iter (list :tuple k v))) ty
                      (lambda (entries) (collect-form ty entries)))))))
            ((member head '("HashSet" "BTreeSet") :test #'equal)
             (let* ((sorted (equal head "BTreeSet"))
                    (elt (arg 0))
                    (ty (list :std (if sorted 'btree-set 'hash-set) elt)))
               (string-case last
                 (("new" "default")
                  (fn nil ty (lambda () (if sorted '(make-btree-set) '(make-hash-set)))))
                 ("with_capacity"
                  (and (not sorted) (fn (list :usize) ty (lambda (n) `(make-hash-set ,n)))))
                 (("from" "from_iter")
                  (fn (list (list :into-iter elt)) ty
                      (lambda (items) (collect-form ty items)))))))))))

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
