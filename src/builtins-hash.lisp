;;;; builtins-hash.lisp -- std::collections::HashMap and HashSet: what can be
;;;; done with each, for the checker and for codegen. rt-hash.lisp does it.
;;;;
;;;; `HashMap<K, V>` is (:std hash-map K V), and at run time a Lisp hash table
;;;; under RUST-EQUAL. `HashSet<T>` is (:std hash-set T): a table that holds
;;;; each element under itself. What `map.entry(key)` gives is
;;;; (:std map-entry K V).

(in-package :clrust)

(defun std-kind-p (ty kind)
  (let ((ty (prune ty)))
    (and (eq (type-head ty) :std) (eq (second ty) kind))))

(defun hash-map-type-p (ty) (std-kind-p ty 'hash-map))
(defun hash-set-type-p (ty) (std-kind-p ty 'hash-set))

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
  (destructuring-bind (k v) (cddr ty)
    (let ((key (list :key k))
          (kref (list :ref nil k))
          (vref (list :ref nil v))
          (vmut (list :ref t v)))
      (flet ((by-locative ()
               ;; is a `&mut V` a locative into the table, rather than the value itself?
               (not (container-type-p v))))
        (string-case name
          ("len" (builtin :ref nil :usize (m) `(hash-table-count ,m)))
          ("is_empty" (builtin :ref nil :bool (m) `(zerop (hash-table-count ,m))))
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
          ("drain" (rt :mut nil (list :iter (list :tuple k v)) 'hash-map-drain))
          ("extend" (builtin :mut (list (list :into-iter (list :tuple k v))) :unit (m entries)
                      `(hash-map-extend ,m ,entries ,@(when (needs-drop-p ty) `(',(drop-descriptor ty))))))
          ("retain" (builtin :mut (list (list :fn (list kref vmut) :bool)) :unit (m keep)
                      `(hash-map-retain ,m ,keep ,(by-locative)
                                        ,@(when (needs-drop-p ty) `(',(drop-descriptor ty))))))
          ;; a Lisp hash table grows as it needs to
          ("reserve" (builtin :mut (list :usize) :unit (m n) `(progn ,m ,n nil)))
          ("shrink_to_fit" (builtin :mut nil :unit (m) `(progn ,m nil))))))))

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
          ("key" (builtin :ref nil (list :ref nil k) (e) `(map-entry-key ,e))))))))

(defun hash-set-method (ty name)
  (let* ((elt (third ty))
         (key (list :key elt))
         (eref (list :ref nil elt))
         (other (list :ref nil ty))
         (theirs (list :iter eref)))
    (string-case name
      ("len" (builtin :ref nil :usize (s) `(hash-table-count ,s)))
      ("is_empty" (builtin :ref nil :bool (s) `(zerop (hash-table-count ,s))))
      ("insert" (rt-dropping elt :mut (list elt) :bool 'hash-set-insert 'hash-set-insert-dropping))
      ("replace" (rt :mut (list elt) (list :option elt) 'hash-set-replace))
      ("contains" (rt :ref (list key) :bool 'hash-map-contains-key))
      ("get" (rt :ref (list key) (list :option eref) 'hash-map-get))
      ("remove" (rt-dropping elt :mut (list key) :bool 'hash-set-remove 'hash-set-remove-dropping))
      ("take" (rt :mut (list key) (list :option elt) 'hash-set-take))
      ("clear" (rt-dropping ty :mut nil :unit 'hash-map-clear 'hash-map-clear-dropping))
      ("iter" (rt :ref nil theirs 'hash-map-keys))
      ("into_iter" (rt :value nil (list :iter elt) 'hash-map-keys))
      ("drain" (rt :mut nil (list :iter elt) 'hash-set-drain))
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
      ("reserve" (builtin :mut (list :usize) :unit (s n) `(progn ,s ,n nil)))
      ("shrink_to_fit" (builtin :mut nil :unit (s) `(progn ,s nil))))))

(defun set-operator (op)
  "The runtime function behind OP between two HashSets, `&a | &b`: it gives
an iterator over the elements that the new set is made of."
  (case op
    (:bit-or 'hash-set-union)
    (:bit-and 'hash-set-intersection)
    (:bit-xor 'hash-set-symmetric-difference)
    (:sub 'hash-set-difference)))

;;; ------------------------------------------------------------------
;;; HashMap::new() and the like

(defun hash-function (segs targs)
  "The associated function of HashMap or HashSet that the path SEGS names."
  (let* ((n (length segs))
         (last (car (last segs)))
         (head (and (> n 1) (nth (- n 2) segs))))
    (flet ((fn (params ret emit) (make-bm nil params ret emit))
           (arg (i) (or (nth i targs) (fresh))))
      (cond ((equal head "HashMap")
             (let* ((k (arg 0)) (v (arg 1)) (ty (list :std 'hash-map k v)))
               (string-case last
                 (("new" "default") (fn nil ty (lambda () '(make-hash-map))))
                 ("with_capacity" (fn (list :usize) ty (lambda (n) `(make-hash-map ,n))))
                 (("from" "from_iter")
                  (fn (list (list :into-iter (list :tuple k v))) ty
                      (lambda (entries) `(iter-collect-map ,entries)))))))
            ((equal head "HashSet")
             (let* ((elt (arg 0)) (ty (list :std 'hash-set elt)))
               (string-case last
                 (("new" "default") (fn nil ty (lambda () '(make-hash-set))))
                 ("with_capacity" (fn (list :usize) ty (lambda (n) `(make-hash-set ,n))))
                 (("from" "from_iter")
                  (fn (list (list :into-iter elt)) ty
                      (lambda (items) `(iter-collect-set ,items)))))))))))

;;; ------------------------------------------------------------------
;;; Looping over one

(defun hash-iteration (ty)
  "What looping over a value of the type TY yields, when TY is a HashMap or
a HashSet, or a reference to one: `for (key, value) in &map`. Otherwise NIL.
\(And when it is the Receiver of a channel: what was sent.)"
  (let* ((ty (prune ty))
         (ref (ref-type-p ty))
         (inner (if ref (prune (third ty)) ty)))
    (flet ((lent (part) (if ref (list :ref nil part) part)))
      (cond ((hash-map-type-p inner)
             (destructuring-bind (k v) (cddr inner)
               (list :tuple (lent k) (if ref (list :ref (second ty) v) v))))
            ((hash-set-type-p inner) (lent (third inner)))
            ((std-kind-p inner 'receiver) (third inner))))))

(defun hash-iter-form (form ty)
  "FORM computes a value of the type TY, which HASH-ITERATION knows how to
loop over. => a form for the iterator"
  (let* ((ty (prune ty))
         (ref (ref-type-p ty))
         (inner (if ref (prune (third ty)) ty)))
    (cond ((std-kind-p inner 'receiver) `(receiver-iter ,form))
          ((hash-set-type-p inner) `(hash-map-keys ,form))
          ;; `for (key, value) in &mut map`, where a `&mut V` is a locative
          ((and ref (second ty) (not (container-type-p (fourth inner))))
           `(hash-map-iter-mut ,form))
          (t `(hash-map-iter ,form)))))
