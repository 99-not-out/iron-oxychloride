;;;; builtins-collections.lisp -- the other collections of std::collections:
;;;; what can be done with each, for the checker and for codegen.
;;;; rt-collections.lisp does it.
;;;;
;;;; `VecDeque<T>` is (:std vec-deque T), `LinkedList<T>` is
;;;; (:std linked-list T) and `BinaryHeap<T>` is (:std binary-heap T). At run
;;;; time each is what a Vec is, so a method that a Vec has under the same
;;;; name, and that means the same, is the Vec's.

(in-package :clrust.compiler)

(defun queue-type-p (ty)
  "Is TY a VecDeque or a LinkedList?"
  (let ((ty (prune ty)))
    (and (eq (type-head ty) :std) (member (second ty) '(vec-deque linked-list)) t)))

(defun deque-type-p (ty) (std-kind-p ty 'vec-deque))
(defun heap-type-p (ty) (std-kind-p ty 'binary-heap))

(defun row-like-p (ty)
  "Is TY one of the collections that is a Vec at run time?"
  (or (queue-type-p ty) (heap-type-p ty)))

;;; ------------------------------------------------------------------
;;; Methods

(defun queue-method (ty name)
  "The methods of a VecDeque; and of a LinkedList, which has fewer of them."
  (let* ((elt (third ty))
         (deque (eq (second ty) 'vec-deque))
         (row (list :vec elt))          ; what it is at run time
         (elt-ref (list :ref nil elt))
         (elt-mut (list :ref t elt))
         (part (list :slice elt)))
    (flet ((of-a-vec (&optional (name name)) (vec-method row name)))
      (string-case name
        ("push_back" (rt :mut (list elt) :unit 'vec-push))
        ("push_front" (builtin :mut (list elt) :unit (q x) `(vec-insert ,q 0 ,x)))
        ("pop_back" (rt :mut nil (list :option elt) 'vec-pop))
        ("pop_front" (rt :mut nil (list :option elt) 'queue-pop-front))
        ("front" (of-a-vec "first"))
        ("back" (of-a-vec "last"))
        ("front_mut" (of-a-vec "first_mut"))
        ("back_mut" (of-a-vec "last_mut"))
        (("len" "is_empty" "clear" "contains" "iter" "iter_mut" "into_iter" "extend") (of-a-vec))
        ("append" (builtin :mut (list (list :ref t ty)) :unit (q other)
                    `(let ((other ,other)) (vec-extend ,q other) (vec-clear other))))
        ("split_off" (rt :mut (list :usize) ty (if deque 'deque-split-off 'linked-list-split-off)))
        (t
         (and deque
              (string-case name
                (("get" "get_mut" "truncate" "retain" "binary_search" "resize" "drain"
                  "reserve" "reserve_exact" "shrink_to_fit" "shrink_to" "capacity")
                 (of-a-vec))
                ("insert" (rt :mut (list :usize elt) :unit 'deque-insert))
                ("remove" (rt :mut (list :usize) (list :option elt) 'deque-remove))
                ("swap" (rt :mut (list :usize :usize) :unit 'deque-swap))
                ("rotate_left" (rt :mut (list :usize) :unit 'deque-rotate-left))
                ("rotate_right" (rt :mut (list :usize) :unit 'deque-rotate-right))
                ("swap_remove_back" (rt :mut (list :usize) (list :option elt) 'deque-swap-remove-back))
                ("swap_remove_front" (rt :mut (list :usize) (list :option elt) 'deque-swap-remove-front))
                ;; all of one is in one piece here, always
                ("make_contiguous" (builtin :mut nil (list :ref t part) (q) q))
                ("as_slices" (builtin :ref nil (list :tuple (list :ref nil part) (list :ref nil part)) (q)
                               `(let ((q ,q)) (vector q (slice q 0 0)))))
                ("as_mut_slices" (builtin :mut nil (list :tuple (list :ref t part) (list :ref t part)) (q)
                                   `(let ((q ,q)) (vector q (slice q 0 0)))))
                ("range" (rt :ref (list (list :range-bounds)) (list :iter elt-ref) 'deque-range))
                ("range_mut" (builtin :mut (list (list :range-bounds)) (list :iter elt-mut) (q bounds)
                               (if (container-type-p elt)
                                   `(deque-range ,q ,bounds)
                                   `(deque-range-mut ,q ,bounds)))))))))))

;;; ------------------------------------------------------------------
;;; VecDeque::new() and the like

(defun collection-function (segs targs)
  "The associated function of VecDeque, LinkedList or BinaryHeap that the
path SEGS names."
  (let* ((n (length segs))
         (last (car (last segs)))
         (head (and (> n 1) (nth (- n 2) segs)))
         (kind (cond ((equal head "VecDeque") 'vec-deque)
                     ((equal head "LinkedList") 'linked-list)
                     ((equal head "BinaryHeap") 'binary-heap))))
    (flet ((fn (params ret emit) (make-bm nil params ret emit)))
      (when kind
        (let* ((elt (or (first targs) (fresh)))
               (ty (list :std kind elt)))
          (string-case last
            (("new" "default") (fn nil ty (lambda () '(make-vec))))
            ("with_capacity" (and (not (eq kind 'linked-list))
                                  (fn (list :usize) ty (lambda (n) `(make-vec ,n)))))
            (("from" "from_iter")
             (fn (list (list :into-iter elt)) ty (lambda (items) (row-collect-form ty items))))))))))

(defun row-collect-form (ty items)
  "The form that makes a VecDeque, a LinkedList or a BinaryHeap, whichever TY
is, of what the iterator that the form ITEMS computes gives."
  (if (heap-type-p ty)
      `(heap-from (iter-collect ,items))
      `(iter-collect ,items)))

(defun heap-method (ty name)
  "The methods of a BinaryHeap."
  (let* ((elt (third ty))
         (row (list :vec elt))
         (elt-ref (list :ref nil elt)))
    (flet ((of-a-vec (&optional (name name)) (vec-method row name)))
      (string-case name
        ("push" (rt :mut (list elt) :unit 'heap-push))
        ("pop" (rt :mut nil (list :option elt) 'heap-pop))
        ("peek" (of-a-vec "first"))
        (("len" "is_empty" "clear" "iter" "into_iter" "as_slice"
          "reserve" "reserve_exact" "shrink_to_fit" "shrink_to" "capacity")
         (of-a-vec))
        ("into_vec" (builtin :value nil row (h) h))
        ("into_sorted_vec" (rt :value nil row 'heap-into-sorted-vec))
        ("extend" (rt :mut (list (list :into-iter elt)) :unit 'heap-extend))
        ("append" (rt :mut (list (list :ref t ty)) :unit 'heap-append))
        ("retain" (builtin :mut (list (list :fn (list elt-ref) :bool)) :unit (h keep)
                    `(heap-retain ,h ,keep
                                  ,@(when (needs-drop-p elt) `(',(drop-descriptor elt))))))
        ("drain" (rt :mut nil (list :iter elt) 'heap-drain))))))

;;; ------------------------------------------------------------------
;;; Looping over one

(defun queue-iteration (ty)
  "What looping over a value of the type TY yields, when TY is a VecDeque, a
LinkedList or a BinaryHeap, or a reference to one. Otherwise NIL. (There is no
looping over a `&mut BinaryHeap`: what it gave could be changed out of order.)"
  (let* ((ty (prune ty))
         (ref (ref-type-p ty))
         (inner (if ref (prune (third ty)) ty)))
    (and (or (queue-type-p inner)
             (and (heap-type-p inner) (not (and ref (second ty)))))
         (if ref (list :ref (second ty) (third inner)) (third inner)))))

(defun queue-iter-form (form ty)
  "FORM computes a value of the type TY, which QUEUE-ITERATION knows how to
loop over. => a form for the iterator"
  (let* ((ty (prune ty))
         (ref (ref-type-p ty))
         (inner (if ref (prune (third ty)) ty)))
    ;; `for x in &mut queue`, where a `&mut T` is a locative
    (if (and ref (second ty) (not (container-type-p (third inner))))
        `(vec-iter-mut ,form)
        `(vec-iter ,form))))
