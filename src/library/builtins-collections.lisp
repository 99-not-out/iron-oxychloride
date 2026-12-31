;;;; builtins-collections.lisp -- the other collections of std::collections:
;;;; what a call of each of their functions becomes. rt-collections.lisp does
;;;; the work.
;;;;
;;;; `VecDeque<T>` is (:std vec-deque T), `LinkedList<T>` is
;;;; (:std linked-list T) and `BinaryHeap<T>` is (:std binary-heap T). At run
;;;; time each is what a Vec is, so a call of a method that does what one of a
;;;; Vec's does becomes what a call of that one does.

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
;;;
;;; They are declared in src/library/std/collections/vec_deque.rs,
;;; linked_list.rs and binary_heap.rs. Here is what a call of one becomes,
;;; where that is not a call of the function of the runtime's that the
;;; declaration names.

(flet ((as (path deque list heap)
         "The names that DEQUE, LIST and HEAP have for what the function at PATH does."
         (loop for (type . name) in `(("std::collections::vec_deque::VecDeque" . ,deque)
                                      ("std::collections::linked_list::LinkedList" . ,list)
                                      ("std::collections::binary_heap::BinaryHeap" . ,heap))
               when name
                 do (same-emitter path (format nil "~A::~A" type name)))))
  (as "std::vec::Vec::len" "len" "len" "len")
  (as "std::vec::Vec::is_empty" "is_empty" "is_empty" "is_empty")
  (as "std::vec::Vec::clear" "clear" "clear" "clear")
  (as "std::vec::Vec::append" "append" "append" nil)
  (as "std::vec::Vec::truncate" "truncate" nil nil)
  (as "std::vec::Vec::retain" "retain" nil nil)
  (as "std::vec::Vec::retain_mut" "retain_mut" nil nil)
  (as "std::vec::Vec::resize" "resize" nil nil)
  (as "std::vec::Vec::capacity" "capacity" nil "capacity")
  (as "std::vec::Vec::shrink_to" "shrink_to" nil "shrink_to")
  (as "std::vec::Vec::shrink_to_fit" "shrink_to_fit" nil "shrink_to_fit")
  (as "std::vec::Vec::as_slice" "make_contiguous" nil "as_slice")
  (as "std::vec::Vec::as_slice" nil nil "into_vec")
  (as "slice::contains" "contains" "contains" nil)
  (as "slice::binary_search" "binary_search" nil nil)
  (as "slice::iter_mut" "iter_mut" "iter_mut" nil)
  (as "slice::first_mut" "front_mut" "front_mut" nil)
  (as "slice::last_mut" "back_mut" "back_mut" nil))

(defemit "std::collections::vec_deque::VecDeque::get_mut" ((elt "T")) (q i)
  (if (container-type-p elt) `(vec-get ,q ,i) `(vec-get-mut ,q ,i)))

(defemit ("std::collections::vec_deque::VecDeque::push_front"
          "std::collections::linked_list::LinkedList::push_front")
    () (q x)
  `(vec-insert ,q 0 ,x))

(defemit "std::collections::vec_deque::VecDeque::range_mut" ((elt "T")) (q bounds)
  (if (container-type-p elt)
      `(deque-range ,q ,bounds)
      `(deque-range-mut ,q ,bounds)))

(defemit ("std::collections::vec_deque::VecDeque::as_slices"
          "std::collections::vec_deque::VecDeque::as_mut_slices")
    () (q)
  `(let ((q ,q)) (vector q (slice q 0 0))))

(defun heap-order (ty)
  "The forms that a function of the runtime's is handed last when it works on
a BinaryHeap of the type TY: the order of what it holds, where that type has
one of its own. A heap is a Vec and keeps none (docs/adr/0022)."
  (let ((elt (third (prune ty))))
    (own-orders (held-order-fn :cmp elt elt))))

(defemit "std::collections::binary_heap::BinaryHeap::push" ((heap "Self")) (h x)
  `(heap-push ,h ,x ,@(heap-order heap)))

(defemit "std::collections::binary_heap::BinaryHeap::pop" ((heap "Self")) (h)
  `(heap-pop ,h ,@(heap-order heap)))

(defemit "std::collections::binary_heap::BinaryHeap::peek_mut" ((heap "Self")) (h)
  `(heap-peek-mut ,h ,@(heap-order heap)))

(defemit "std::collections::linked_list::LinkedList::extract_if" ((elt "T")) (row passes)
  `(vec-extract-if ,row '(nil) ,passes ,(lent-in-place-p elt)))

(defemit "std::collections::binary_heap::BinaryHeap::append" ((heap "Self")) (h other)
  `(heap-append ,h ,other ,@(heap-order heap)))

(defemit "std::collections::binary_heap::BinaryHeap::into_sorted_vec" ((heap "Self")) (h)
  `(heap-into-sorted-vec ,h ,@(heap-order heap)))

(defemit "std::collections::binary_heap::BinaryHeap::retain" ((elt "T")) (h keep)
  `(heap-retain ,h ,keep ,@(own-orders (and (needs-drop-p elt) `',(drop-descriptor elt))
                                       (held-order-fn :cmp elt elt))))

;;; ------------------------------------------------------------------
;;; VecDeque::from(..) and the like

(defun heap-from-form (ty row)
  "The form that makes a BinaryHeap of the type TY of the Vec that the form
ROW computes, which is nobody else's."
  `(heap-from ,row ,@(heap-order ty)))

(defun row-collect-form (ty items)
  "The form that makes a VecDeque, a LinkedList or a BinaryHeap, whichever TY
is, of what the iterator that the form ITEMS computes gives."
  (if (heap-type-p ty)
      (heap-from-form ty `(iter-collect ,items))
      `(iter-collect ,items)))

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
