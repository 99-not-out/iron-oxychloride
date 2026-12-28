;;;; drops.lisp -- when a value is dropped
;;;;
;;;; Most values need nothing done when their owner is done with them: the
;;;; garbage collector has them in the end. An Rc is different, because a
;;;; program can ask it how many owners it has; so is what a RefCell lends
;;;; itself out by, a Ref or a RefMut, because the RefCell is asked for
;;;; another; and so is a type with an `impl Drop`, which is told. For values
;;;; of such types, and of types that hold them, the generated code does
;;;; three things:
;;;;
;;;;   * a variable that owns one drops it when its scope is left, however it
;;;;     is left: (unwind-protect body (drop-value x));
;;;;   * a place that one is moved out of is left holding the symbol %MOVED,
;;;;     which is not dropped: (shiftf x '%moved). Rust knows when it compiles
;;;;     whether a variable still holds its value; this finds out as it runs;
;;;;   * a value that no variable was given, as in `f(&make())`, is put on
;;;;     the list of its statement's temporaries, and dropped after it.
;;;;
;;;; Nothing here is done for a program that has no such types: NEEDS-DROP-P
;;;; is false of all of its types, and the code is what it always was.
;;;;
;;;; A value is dropped by its type, not by what it is found to hold: a
;;;; `(&Chart, Rc<Log>)` owns the second part and has only borrowed the first,
;;;; and the two look alike in the tuple. See DROP-DESCRIPTOR.

(in-package :clrust.compiler)

(defvar *drop-memo* nil
  "During one compilation: struct or enum type -> whether its values need dropping.")

(defvar *temp-frame* nil
  "While the code of a statement is generated: (variable . used-p), for the
variable that the statement's temporaries are pushed on.")

(defvar *kept-frame* nil
  "While the code for what a `let` gives its variable is generated: the same,
for the temporaries that last as long as the block the `let` is in.")

(defvar *kept-nodes* '()
  "And the expressions whose values those are: see KEPT-TEMPORARIES.")

(defvar *taken-checked* nil
  "NIL, or a function that is told how the code generator wrote out each
place that the checker of moves took for moved out of: see TAKEN-CHECK. It is
for testing the compiler, and tests/interop.lisp uses it.")

(defun drop-impl-p (ty)
  "Has the struct or enum type TY an `impl Drop` of its own?"
  (let ((adt (adt-of ty)) (drop (std-trait "Drop")))
    (and adt drop
         (cl:some (lambda (impl) (eq (adt-of (timpl-self-type impl)) adt)) (impls-of drop ty)))))

(defun adt-field-types (adt)
  (append (mapcar #'field-type (adt-fields adt))
          (loop for variant in (adt-variants adt)
                append (mapcar #'field-type (variant-fields variant)))))

(defun adt-needs-drop-p (ty seen)
  "SEEN: the types being looked into, of which TY may be a part: structs and
enums, and trait objects (see DYN-NEEDS-DROP-P)."
  (let ((ty (resolve ty)) (adt (adt-of ty)))
    (cond ((or (null adt) (member ty seen :test #'equal)) nil)
          ((and *drop-memo* (nth-value 1 (gethash ty *drop-memo*)))
           (values (gethash ty *drop-memo*)))
          (t (let* ((inside (cons ty seen))
                    (result (and (or (drop-impl-p ty)
                                     (cl:some (lambda (arg) (needs-drop-p arg inside)) (cddr ty))
                                     (cl:some (lambda (field) (needs-drop-p field inside))
                                              (adt-field-types adt)))
                                 t)))
               ;; a No found while a type that holds this one was still being
               ;; looked into may not be the whole answer; nor is one about a
               ;; type that is not settled yet
               (when (and *drop-memo* (or result (null seen)) (null (type-vars-in ty)))
                 (setf (gethash ty *drop-memo*) result))
               result)))))

(defun dyn-needs-drop-p (ty seen)
  "A trait object: does anything that could be behind it need dropping? Behind
one of a trait of the standard library there could be anything, the library
having implemented it for types of its own: a `dyn Display` may be an Rc.
SEEN: the types being looked into, of which TY may be a part. What is behind
a trait object may own one of the same trait, as a convoy of vessels is a
vessel: the trait object is then among them, and is not looked into again."
  (and (not (member ty seen :test #'equal))
       (let ((inside (cons ty seen)))
         (cl:some (lambda (trait)
                    (or (and (trait-std trait) (drops-in-use-p))
                        (cl:some (lambda (impl) (needs-drop-p (timpl-self-type impl) inside))
                                 (trait-impls trait))))
                  (trait-closure (second ty))))))

(defun drops-in-use-p ()
  "Has the crate an Rc, a RefCell that is borrowed, or an `impl Drop`? Until
it has, nothing in it needs dropping, and the Lisp written for it is what it
would be without this file."
  (and *crate* (crate-drops *crate*)))

(defun needs-drop-p (ty &optional seen)
  "Does a value of the type TY have something done to it when its owner is
done with it? An Rc does, and a Weak, and a Ref or a RefMut, and a type with
an `impl Drop`, and the end of a pipe to another program, and whatever holds
one of those. A closure may own one that it captured, and only the closure
knows: so, in a crate that has such types at all, does a closure, and a
LazyLock, which holds one until it is looked at. What a `thread_local!`
declares is never dropped itself: each thread drops its own, as it ends."
  (let ((ty (prune ty)))
    (if (atom ty)
        ;; (the end of a pipe to another program, which is shut: see rt-process.lisp)
        (and (member ty *dropped-opaque-types*) t)
        (case (car ty)
          (:std (case (second ty)
                  ((rc weak arc sync-weak cell-ref cell-mut mutex-guard rw-read-guard
                    rw-write-guard sender sync-sender receiver)
                   t)
                  ((map-entry local-key) nil)
                  ;; (until it is looked at it holds a closure, which may own anything)
                  ((lazy-lock lazy-cell) (or (needs-drop-p (third ty) seen) (drops-in-use-p)))
                  (t (cl:some (lambda (arg) (needs-drop-p arg seen)) (cddr ty)))))
          ((:box :vec :option :array :slice) (needs-drop-p (second ty) seen))
          (:result (or (needs-drop-p (second ty) seen) (needs-drop-p (third ty) seen)))
          (:tuple (cl:some (lambda (part) (needs-drop-p part seen)) (cdr ty)))
          (:adt (adt-needs-drop-p ty seen))
          ;; (nothing that is Copy has a `drop`)
          (:dyn (and (not (copy-type-p ty)) (dyn-needs-drop-p ty seen)))
          ((:fn :param) (drops-in-use-p))
          (t nil)))))

(defun drop-descriptor (ty)
  "How a value of the type TY is dropped: what DROP-AS (rt-rc.lisp) is told.
NIL where there is nothing to do, as for a reference; T where the value knows
for itself, as a struct does by its DROP-PLAN, and a trait object, and a
closure; otherwise the parts of it that are owned, by their own types."
  (let ((ty (prune ty)))
    (and (needs-drop-p ty)
         (case (type-head ty)
           (:std (case (second ty)
                   ((rc arc) (list :rc (drop-descriptor (third ty))))
                   ((weak sync-weak) :weak)
                   ((cell-ref cell-mut mutex-guard rw-read-guard rw-write-guard) :guard)
                   ((hash-map btree-map)
                    (list :map (drop-descriptor (third ty)) (drop-descriptor (fourth ty))))
                   ((hash-set btree-set) (list :map (drop-descriptor (third ty)) nil))
                   ((vec-deque linked-list binary-heap) (list :seq (drop-descriptor (third ty))))
                   ((ref-cell cell mutex rw-lock once-lock once-cell)
                    (list :cell (drop-descriptor (third ty))))
                   ((lazy-lock lazy-cell) (list :lazy (drop-descriptor (third ty))))
                   ((join-handle scoped-join-handle) (list :handle (drop-descriptor (third ty))))
                   (receiver (list :receiver (drop-descriptor (third ty))))
                   ((poison-error send-error try-send-error)
                    (list :held (drop-descriptor (third ty))))
                   (t t)))
           (:box (drop-descriptor (second ty)))
           ((:vec :array :slice) (list :seq (drop-descriptor (second ty))))
           (:option (list :option (drop-descriptor (second ty))))
           (:result (list :result (drop-descriptor (second ty)) (drop-descriptor (third ty))))
           (:tuple (cons :tuple (mapcar #'drop-descriptor (cdr ty))))
           (t t)))))

(defun drop-how-form (form how)
  "A form that drops the value of FORM as HOW says: what DROP-DESCRIPTOR made
of its type."
  (if (eq how t)
      `(drop-value ,form)
      `(drop-as ,form ',how)))

(defun drop-form (form type)
  "A form that drops the value of FORM, which is of the type TYPE."
  (drop-how-form form (drop-descriptor type)))

(defun drop-plan-form (type-sym fields)
  "A form that says, for the struct or enum variant TYPE-SYM, which of its
fields are dropped with it, and how: ((accessor . how) ...)."
  `(setf (get ',type-sym 'drop-plan)
         ',(loop for field in fields
                 for how = (drop-descriptor (field-type field))
                 when how collect (cons (field-accessor field) how))))

;;; A clone goes by the type as well. `Vec<&Chart>` is cloned into another
;;; Vec that refers to the same charts; a Vec<Chart>, into one of new charts.

(defun clone-descriptor (ty)
  "How a value of the type TY is cloned: what CLONE-AS (rt-rc.lisp) is told.
T where CLONE-VALUE does it, which is wherever there is no reference to tell
from a value: a struct sees to its own fields, by its CLONE-PLAN. :SHARE for
a reference, whose clone refers to the same thing. Otherwise by parts."
  (let ((ty (prune ty)))
    (flet ((of (head &rest parts)
             (if (every (lambda (part) (eq part t)) parts) t (cons head parts))))
      (if (atom ty)
          t
          (case (car ty)
            (:ref :share)
            (:box (clone-descriptor (second ty)))
            ((:vec :array :slice) (of :seq (clone-descriptor (second ty))))
            (:option (of :option (clone-descriptor (second ty))))
            (:result (of :result (clone-descriptor (second ty)) (clone-descriptor (third ty))))
            (:tuple (apply #'of :tuple (mapcar #'clone-descriptor (cdr ty))))
            ;; an iterator and its clone share each item where that does no harm: one
            ;; that is `Copy` and is no heap object here, and a reference
            (:iter (let ((item (second ty)))
                     (of :iter (if (and (copy-type-p item) (not (needs-copy-p item))
                                        (not (needs-drop-p item)))
                                   :share
                                   (clone-descriptor item)))))
            (:std (case (second ty)
                    ((hash-map btree-map)
                     (of :map (clone-descriptor (third ty)) (clone-descriptor (fourth ty))))
                    ;; (a set is known when it is met: nothing is said of its values)
                    ((hash-set btree-set) (of :map (clone-descriptor (third ty))))
                    ((vec-deque linked-list binary-heap) (of :seq (clone-descriptor (third ty))))
                    ((ref-cell cell) (of :cell (clone-descriptor (third ty))))
                    (t t)))
            (t t))))))

(defun clone-form (form type)
  "A form for a clone of the value of FORM, which is of the type TYPE."
  (let ((how (clone-descriptor type)))
    (cond ((eq how t) `(clone-value ,form))
          ((eq how :share) form)
          (t `(clone-as ,form ',how)))))

(defun clone-how (type)
  "The arguments that tell a function of the runtime how a value of the type
TYPE is cloned: none, where CLONE-VALUE does it."
  (let ((how (clone-descriptor type)))
    (if (eq how t) '() `(',how))))

(defun clone-plan-form (type-sym fields)
  "A form that says which fields of the struct or enum variant TYPE-SYM are
references, or have one in them, and how those are cloned: ((accessor . how)
...). NIL if it has none: then #[derive(Clone)] is CLONE-VALUE of each field."
  (let ((plan (loop for field in fields
                    for how = (clone-descriptor (field-type field))
                    unless (eq how t) collect (cons (field-accessor field) how))))
    (and plan `(setf (get ',type-sym 'clone-plan) ',plan))))

(defun maybe-owning-p (ty)
  "Is TY a type that Rust copies freely and that may all the same hold a
closure that owns something: `fn(i32) -> i32`, `impl Fn()`, a pair of those?
Whether a value of it is moved or copied is found out as the program runs."
  (and (copy-type-p ty) (needs-drop-p ty)))

;;; ------------------------------------------------------------------
;;; Moves

(defun place-root-own-p (expr)
  "Is the place EXPR a variable of the function's, or part of one, or part
of a temporary? (Nothing is moved out of a static.)"
  (loop
    (case (car expr)
      (:path (return (and (info expr :var) t)))
      ((:field :index) (setf expr (second expr)))
      (:unary (setf expr (third expr)))
      (t (return t)))))

(defun made-box-root (node)
  "If NODE is `*made`, or `**made`, where MADE is a Box that is in no place,
having just been made or been handed back by a call: MADE. What such a Box
holds is nowhere but in the Box, and a Box here is what it holds: so there is
no place that NODE is taken out of, and its value is the value of MADE."
  (let ((root node))
    (loop while (and (eq (car root) :unary) (eq (second root) :deref)
                     (eq (type-head (prune (ty-of (third root)))) :box)
                     (or (eq root node) (atom (info root :coerce))))
          do (setf root (third root)))
    (and (not (eq root node)) (not (place-expr-p root)) root)))

(defun moved-p (node)
  "Is the expression NODE, where its value is taken, a move out of a place
that then has nothing left to drop?"
  (and (place-expr-p node) (place-root-own-p node) (needs-drop-p (ty-of node))
       (not (made-box-root node))))

(defun taken-check (node taken)
  "NODE is being written out: with TAKEN, as a value that is taken out of
where it is, and otherwise as one that stays there. The checker of moves went
over the same expression first (moves.lisp), and where it took NODE for a
place that is moved out of by being named, it said so. If it did, and the
value is one that has to be dropped, the two had better agree: a place that
the checker has as moved and that is written out as one that stays is dropped
by its owner as well as by whoever was given the value, as what `for` went
through by value once was. That would be a fault in the compiler, and not in
the program: so nothing is refused for it. Whoever tests the compiler is told,
through *TAKEN-CHECKED*."
  (when (and *taken-checked* (info node :moved-out) (moved-p node))
    (funcall *taken-checked* node taken)))

(defun temporary-p (node)
  "Does the expression NODE make a value that somebody has to drop?"
  (and (not (place-expr-p node))
       (not (and (eq (car node) :path) (not (eq (info node :kind) :unit-struct))))
       (needs-drop-p (ty-of node))))

;;; ------------------------------------------------------------------
;;; What a closure takes
;;;
;;; As rustc does (since the 2021 edition), a closure takes places, not
;;; variables: `move || boat.chart.len()` takes `boat.chart`, and leaves the
;;; rest of `boat` where it is. A place is written here as a path: the
;;; variable, then the fields gone through, (VAR FIELD ...), where a field is
;;; a FIELD or, in a tuple, a number. A field reached through a reference, a
;;; Box or an Rc is no part of the variable, and the path stops before it.
;;;
;;; The body of a closure is written out twice. The first time finds out what
;;; it refers to, and what it moves out of; from that, CLOSURE-CAPTURES says
;;; what the closure takes by value. The second time, each of those is a
;;; variable of the closure's own, which the place is moved or copied into
;;; when the closure is made: see (DEFGEN (:CLOSURE ...)).

(defstruct cframe
  depth                                 ; the closure's, as the checker counted it
  (mentions '())                        ; paths the body refers to, latest first
  (maybe '())                           ; ... takes, if they turn out to own something
  (moves '()))                          ; ... moves out of

(defvar *closure-frames* nil
  "While the body of a closure is written: a CFRAME for it, and for each
closure it is inside, innermost first.")
(defvar *captures* nil
  "While the body of a closure is written for the second time: (path . variable)
for each place that it, or a closure it is inside, takes by value.")
(defvar *in-place* nil
  "True while the start of a place is written whose whole path was noted already.")

(defun place-path (expr)
  "The path of the place EXPR, if it is a variable or a field of one."
  (case (car expr)
    (:path (let ((var (info expr :var))) (and var (list var))))
    (:field (let ((base (place-path (second expr))))
              (and base
                   (member (type-head (prune (ty-of (second expr)))) '(:adt :tuple))
                   (append base (list (or (info expr :field) (info expr :tuple-index)))))))))

(defun path-type (path)
  (let ((ty (prune (var-type (car path)))))
    (dolist (step (cdr path) ty)
      (setf ty (prune (if (integerp step) (nth (1+ step) ty) (field-type step)))))))

(defun path-prefixes (path)
  "The paths that PATH is a part of, the variable first."
  (loop for n from 1 below (length path) collect (subseq path 0 n)))

(defun proper-prefix-p (a b)
  (and (< (length a) (length b)) (equal a (subseq b 0 (length a)))))

(defun note-path (path &optional how)
  "The code being written refers to the place PATH. HOW: :MOVE if it moves
out of it, :MAYBE if it does when what is there owns something."
  (dolist (frame *closure-frames*)
    (when (< (var-depth (car path)) (cframe-depth frame))
      (pushnew path (cframe-mentions frame) :test #'equal)
      (case how
        (:move (pushnew path (cframe-moves frame) :test #'equal))
        (:maybe (pushnew path (cframe-maybe frame) :test #'equal))))))

(defun note-move (node)
  "The code being written takes the value of the place NODE."
  (when *closure-frames*
    (let ((ty (prune (ty-of node))))
      (unless (and (copy-type-p ty) (not (maybe-owning-p ty)))
        ;; (a `&mut` handed on is lent again, not given away)
        (let ((how (cond ((maybe-owning-p ty) :maybe)
                         ((and (ref-type-p ty) (second ty)) nil)
                         (t :move))))
          ;; what is moved out from behind a Box takes the Box with it
          (loop for expr = node then (case (car expr)
                                       ((:field :index) (second expr))
                                       (:unary (third expr)))
                while expr
                do (let ((path (place-path expr)))
                     (when path (return (note-path path how))))))))))

(defun captured (path)
  "The variable that stands for the place PATH in the closure being written."
  (cdr (assoc path *captures* :test #'equal)))

(defun path-form (path)
  "The Lisp place for PATH, where the code being written is."
  (let* ((known (loop for n from (length path) downto 1
                      for symbol = (captured (subseq path 0 n))
                      when symbol return (cons n symbol)))
         (form (if known (cdr known) (var-ref (car path)))))
    (dolist (step (nthcdr (if known (car known) 1) path) form)
      (setf form (if (integerp step)
                     `(svref ,form ,step)
                     `(,(field-accessor step) ,form))))))

(defun owned-path (path)
  "The place that is taken when PATH is taken by value: itself, unless that
would move a field out of something with an `impl Drop`, which goes whole."
  (if (copy-type-p (path-type path))
      path
      (or (find-if (lambda (prefix) (drop-impl-p (path-type prefix))) (path-prefixes path))
          path)))

(defun path-before-p (a b roots)
  "Is the place A dropped before B? Variables in the order the closure names
them, and the fields of one in their own order."
  (let ((ra (position (car a) roots)) (rb (position (car b) roots)))
    (if (/= ra rb)
        (< ra rb)
        (loop for x in (cdr a)
              for y in (cdr b)
              for i = (if (integerp x) x (field-index x))
              for j = (if (integerp y) y (field-index y))
              do (when (/= i j) (return (< i j)))
              finally (return nil)))))

(defun closure-captures (frame move)
  "What the closure that FRAME is for takes by value, having referred to and
moved what FRAME says: ((path . variable) ...), in the order they are
dropped. With MOVE it is a `move` closure, which takes all it refers to."
  (let* ((mentions (reverse (cframe-mentions frame)))
         (roots (remove-duplicates (mapcar #'car mentions) :from-end t))
         (taken (if move
                    mentions
                    ;; what is moved out of, and with it whatever else of the
                    ;; same variable the closure refers to that it is a part of
                    (mapcar (lambda (path)
                              (or (find-if (lambda (prefix) (member prefix mentions :test #'equal))
                                           (path-prefixes path))
                                  path))
                            (append (reverse (cframe-moves frame)) (reverse (cframe-maybe frame))))))
         (taken (remove-duplicates (mapcar #'owned-path taken) :test #'equal))
         (taken (remove-if (lambda (path)
                             (cl:some (lambda (other) (proper-prefix-p other path)) taken))
                           taken)))
    (mapcar (lambda (path) (cons path (make-symbol (string-upcase (var-name (car path))))))
            (stable-sort taken (lambda (a b) (path-before-p a b roots))))))

(defun capture-take (path)
  "The form that gives a closure the place PATH, where the closure is made."
  (let ((form (path-form path)) (ty (path-type path)))
    (cond ((maybe-owning-p ty)
           (note-path path :maybe)
           `(take-if-owning ,form ,(needs-copy-p ty)))
          ((needs-copy-p ty) (note-path path) `(copy-value ,form))
          ((copy-type-p ty) (note-path path) form)
          ((and (ref-type-p ty) (second ty)) (note-path path) form)
          ((needs-drop-p ty) (note-path path :move) `(shiftf ,form '%moved))
          (t (note-path path :move) form))))

(defun lent-fn-form (form type)
  "FORM computes a closure of the type TYPE, by a reference that is given
where a closure is taken to keep: `shown(&lit)`, for a `job: impl Fn() -> u32`.
A closure is a Lisp function, and so is a reference to one; but whoever keeps
the reference does not own what the closure does, and is not to drop it. So a
closure that owns something goes there as a function that calls it, and that
owns nothing."
  (if (drops-in-use-p)
      (let ((f (gensym "F"))
            (arguments (loop repeat (length (second type)) collect (gensym "A"))))
        `(let ((,f ,form))
           (if (owns-p ,f)
               (lambda ,arguments (funcall ,f ,@arguments))
               ,f)))
      form))

(defun capture-clone (path variable)
  "The form that gives a clone of a closure its own of what VARIABLE holds:
what the closure took of the place PATH."
  (let ((ty (path-type path)))
    (cond ((ref-type-p ty) variable)    ; a reference: both point at the one thing
          ((maybe-owning-p ty) `(clone-value ,variable))
          ((needs-copy-p ty) `(copy-value ,variable))
          ((copy-type-p ty) variable)
          (t (clone-form variable ty)))))

(defun capture-forms (captures function)
  "FUNCTION, the form of a closure, with what it takes by value given to it."
  (let ((variables (mapcar #'cdr captures))
        (takes (mapcar (lambda (capture) (capture-take (car capture))) captures))
        (owned (loop for (path . variable) in captures
                     when (needs-drop-p (path-type path)) collect (cons path variable))))
    (cond ((null captures) function)
          ((null owned) `(let ,(mapcar #'list variables takes) ,function))
          ;; a closure that owns something can be dropped, and cloned: MAKE is
          ;; called once here, and once more for each clone
          (t (let ((make (gensym "CLOSURE")))
               `(labels ((,make ,variables
                           (owning-closure
                            ,function
                            (lambda ()
                              ,@(loop for (path . variable) in owned
                                      collect (drop-form `(shiftf ,variable '%moved)
                                                         (path-type path))))
                            (lambda ()
                              (,make ,@(loop for (path . variable) in captures
                                             collect (capture-clone path variable)))))))
                  (,make ,@takes)))))))

;;; ------------------------------------------------------------------
;;; Temporaries

(defun temp-form (form type &optional node)
  "FORM makes a value of the type TYPE that no variable is given: the value
of the expression NODE. => a form that makes it and puts it among the
temporaries of the statement being generated, or of the block, if it is one
that a `let` keeps"
  (let ((frame (if (member node *kept-nodes* :test #'eq) *kept-frame* *temp-frame*)))
    (cond ((null frame) form)
          (t (setf (cdr frame) t)
             `(note-temp ,form ,(car frame) ,(drop-descriptor type))))))

(defun kept-temporaries (init)
  "The expressions in INIT, which a `let` gives to its pattern, whose values
Rust keeps until the end of the block when no variable has them. That is what
a `&` is taken of, where the `&` is the whole of INIT or stands where its
value comes from: an element of a tuple or an array, a field of a struct,
what a tuple struct or `Some` is made of, the last line of a block, an arm of
an `if` or a `match`. And if that is a field or an element of something, or
what something points at, it is the something. (`let n = &log.borrow().len();`
keeps the number. The Ref was only made on the way to it, and goes at the end
of the `let`.)"
  (let ((kept '()))
    (labels ((where-it-comes-from (node)
               (case (car node)
                 (:ref (keep (third node))
                  (where-it-comes-from (third node)))
                 ((:tuple :array) (mapc #'where-it-comes-from (second node)))
                 (:cast (where-it-comes-from (second node)))
                 (:struct-lit (loop for (nil value) in (third node)
                                    do (where-it-comes-from value)))
                 (:call (when (member (info node :call) '(:some :ok :err :variant :struct))
                          (mapc #'where-it-comes-from (third node))))
                 (:block (when (third node) (where-it-comes-from (third node))))
                 (:if (where-it-comes-from (third node))
                  (when (fourth node) (where-it-comes-from (fourth node))))
                 (:if-let (where-it-comes-from (fourth node))
                  (when (fifth node) (where-it-comes-from (fifth node))))
                 (:match (loop for (nil nil body) in (third node)
                               do (where-it-comes-from body)))))
             (keep (node)
               (case (car node)
                 ((:field :index) (keep (second node)))
                 (:unary (if (eq (second node) :deref)
                             (keep (third node))
                             (push node kept)))
                 (t (push node kept)))))
      (where-it-comes-from init))
    kept))

(defun frame-forms (frame forms)
  "FORMS were generated with FRAME as *TEMP-FRAME*. => forms that do the same
and then drop the temporaries, if there were any"
  (if (cdr frame)
      `((let ((,(car frame) nil))
          (unwind-protect ,(progn-form forms)
            (drop-all ,(car frame)))))
      forms))

(defun call-with-temps (thunk)
  "The forms that THUNK returns, as a statement of their own: temporaries
made in them are dropped after them."
  (let ((frame (cons (gensym "TEMPS") nil)))
    (frame-forms frame (let ((*temp-frame* frame)) (funcall thunk)))))

(defmacro with-temps (&body body)
  "BODY returns one form. => that form as a statement of its own"
  `(progn-form (call-with-temps (lambda () (list (progn ,@body))))))

;;; Rust drops a temporary at the end of the statement it was made in, or
;;; sooner: at the end of the body of an `if`, of a loop or of a match arm,
;;; of the condition of an `if` or a `while`, of what an arm asks, and of
;;; each side of an `&&` or an `||`. A block that is none of those keeps what
;;; its last line made for the statement it is in (until the 2024 edition).
;;; Where that matters is a RefCell, which will not be borrowed to be written
;;; while a Ref of the turn before is still about.

(defun body-forms (block)
  "The forms of BLOCK, the body of an `if`, of a loop or of a match arm:
temporaries made in its last line are dropped with it."
  (call-with-temps (lambda () (block-forms block))))

;;; ------------------------------------------------------------------
;;; Operands
;;;
;;; What a call is given, and what a tuple, an array or a struct is made of,
;;; is worked out a part at a time. A part that was moved out of a variable,
;;; or made for this, is nobody's until the whole takes it: and in Rust the
;;; expression owns it meanwhile. When a later part leaves, by `?`, `return`,
;;; `break`, `continue` or a panic, the parts that were ready are dropped, the
;;; last of them first, and before anything else that the statement made. So
;;; a part that will need dropping, and has a part after it that may leave, is
;;; given a variable of its own, which drops it unless the whole took it:
;;;
;;;   (let ((cask (fill "the first")))
;;;     (unwind-protect
;;;          (let ((by (measure known)))           ; which may leave
;;;            (rack (shiftf cask '%moved) by))
;;;       (drop-value cask)))
;;;
;;; Where no later part can leave, the forms are what they always were.

(defun cannot-leave-p (node)
  "Is NODE an expression that only looks at what is there already: one that
nothing can go wrong in, and that nothing leaves? No more is asked than is
seen at a glance: of a call, of arithmetic and of an index the answer is no."
  (and (atom (info node :coerce))       ; (a conversion may be the program's own code)
       (not (info node :items-copied))
       (case (car node)
         ((:lit-int :lit-float :lit-bool :lit-char :lit-str :lit-bytes :closure) t)
         (:path (or (info node :var)
                    (not (eq (info node :kind) :global))
                    ;; (a `const` that is not `Copy` is cloned where it is named)
                    (let ((g (info node :gvar)))
                      (not (and (eq (gvar-kind g) :const) (not (copy-type-p (gvar-type g))))))))
         ;; (what a LazyLock holds is made when it is first looked at)
         (:field (and (cannot-leave-p (second node))
                      (notany #'lazy-inner (deref-chain (ty-of (second node))))))
         (:unary (and (eq (second node) :deref)
                      (not (info node :op-method))
                      (cannot-leave-p (third node))
                      (notany #'lazy-inner (deref-chain (ty-of (third node))))))
         (:ref (cannot-leave-p (third node)))
         (:cast (cannot-leave-p (second node)))
         ((:tuple :array) (every #'cannot-leave-p (second node)))
         (:call (and (member (info node :call) '(:some :ok :err :variant :struct))
                     (every #'cannot-leave-p (third node))))
         (:struct-lit (and (null (fourth node))
                           (every (lambda (field) (cannot-leave-p (second field))) (third node))))
         (t nil))))

(defun const-rooted-p (expr)
  "Is the place EXPR a `const`, or part of one? Each time that a `const` is
named it is a value of its own."
  (loop
    (case (car expr)
      (:path (return (let ((g (info expr :gvar)))
                       (and g (eq (gvar-kind g) :const)))))
      ((:field :index) (setf expr (second expr)))
      (:unary (setf expr (third expr)))
      (t (return nil)))))

(defun operand-how (node)
  "How the value that GEN-VALUE makes of NODE is dropped, if it is one that
whoever is given it has to drop: what DROP-AS is told. NIL if there is nothing
to drop, or if the value is not NODE's own any more: an iterator made of it,
or what the program's `Into` made of it."
  (let ((coerce (info node :coerce)) (ty (ty-of node)))
    (and (needs-drop-p ty)
         (not (info node :items-copied))
         (if (place-expr-p node)
             (or (place-root-own-p node) (const-rooted-p node))
             (temporary-p node))
         (cond ((atom coerce) (drop-descriptor ty))
               ;; (a trait object knows how it is dropped)
               ((member (first coerce) '(:dyn :upcast)) t)
               (t nil)))))

(defun value-operand (node)
  "NODE as a part that is taken by value, for OPERANDS-FORM: (form node how)."
  (list (gen-value node) node (operand-how node)))

(defun operands-form (operands build)
  "The form of a whole that is made of parts: a call, a tuple, an array, a
struct. OPERANDS has (form node how) for each part, in the order that they
are worked out: the form of its value, the expression, and how the value is
dropped if it is nobody's until the whole takes it (NIL if it has an owner, or
needs nothing). BUILD makes the form of the whole from a form for each part.

Where a part that is nobody's has a part after it that may leave, it is kept
in a variable until the whole takes it, and dropped if that never happens;
and every part before the last that may leave is worked out in its turn."
  (let* ((last (position-if-not #'cannot-leave-p operands :key #'second :from-end t))
         (first (and last (position-if #'third operands :end last))))
    (if (null first)
        (funcall build (mapcar #'first operands))
        (let* ((names (loop for (form nil how) in operands
                            for i from 0
                            collect (cond ((> i last) nil)
                                          ((and how (< i last)) (gensym "OPERAND"))
                                          ((constantp form) nil)
                                          (t (gensym "PART")))))
               (body (funcall build
                              (loop for (form nil how) in operands
                                    for name in names
                                    for i from 0
                                    collect (cond ((null name) form)
                                                  ((and how (< i last)) `(shiftf ,name '%moved))
                                                  (t name)))))
               (bindings '()))
          ;; from the last part that is kept back to the first: each that is
          ;; nobody's guards all that comes after it
          (loop for i from last downto 0
                for (form nil how) = (nth i operands)
                for name = (nth i names)
                do (when name
                     (when (and how (< i last))
                       (setf body `(unwind-protect ,(if bindings `(let* ,bindings ,body) body)
                                     ,(drop-how-form name how))
                             bindings '()))
                     (push (list name form) bindings)))
          (if bindings `(let* ,bindings ,body) body)))))

;;; ------------------------------------------------------------------
;;; Owners

(defun owned-forms (variable type forms)
  "FORMS, after which what VARIABLE holds is dropped, if a value of the type
TYPE needs that."
  (if (needs-drop-p type)
      `((unwind-protect ,(progn-form forms)
          ,(drop-form variable type)))
      forms))

(defun binds-whole-p (pat)
  "Does the pattern PAT take the whole of what it is matched against, by
value, as `other` and `all @ Some(_)` do?"
  (and (eq (car pat) :p-bind)
       (info pat :var)
       (eq (info pat :mode) :move)
       (needs-drop-p (ty-of pat))))
