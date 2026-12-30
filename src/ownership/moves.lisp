;;;; moves.lisp -- a value that is used after it was moved
;;;;
;;;; In Rust a value has one owner. `let b = a;` gives what `a` owned to `b`,
;;;; and `a` may not be read again until it is given something else: rustc
;;;; refuses the program. Nothing here needs that to run it -- the string is
;;;; still where it was -- but a program that Rust refuses is not Rust, and so
;;;; it is refused here too, with rustc's own error (E0382 and its relatives).
;;;;
;;;; A function's body is gone over once its types are known, in the order it
;;;; is evaluated, keeping the places that have nothing in them:
;;;;
;;;;   * a place is a variable, or a part of one that can be moved out on its
;;;;     own: (VAR), (VAR FIELD), (VAR 0 FIELD), (VAR :DEREF) for what a Box
;;;;     holds. What is reached through a reference, an Rc or an index is not
;;;;     the variable's to give away: moving it out is an error of its own
;;;;     (E0507, E0508), and so is moving a field out of a value whose type
;;;;     has a `drop` to run on the whole of it (E0509);
;;;;   * where two ways through the code meet, a place is gone if it is gone
;;;;     on either. A loop's body is gone over twice, the second time knowing
;;;;     what an earlier turn of the loop moved. After `return`, `break` or a
;;;;     panic nothing is looked at, for nothing runs;
;;;;   * a `let x;` makes a variable with nothing in it yet (E0381);
;;;;   * only what is certain is refused: a `&mut` that is passed on is taken
;;;;     to be lent again, as it nearly always is;
;;;;   * a closure is Copy if all that it took is, and that is known of one
;;;;     for as long as it is in the variable that it was first given to. One
;;;;     that gives away what it took can be called once, and the call uses
;;;;     it up. What is declared to be an `Fn(..)`, `FnMut(..)` or
;;;;     `FnOnce(..)` is not Copy, unless it says so; and where a closure is
;;;;     written for one of the first two, which can be called again, what it
;;;;     took cannot be moved out of it (E0507 again).
;;;;
;;;; The errors are rustc's, to the word, and point where rustc points. Of the
;;;; uses of one value after it went, rustc reports one: the first that it
;;;; comes to, and it does not come to them in the order they are written in.
;;;; It cuts a function up into blocks, each a stretch of code with one way
;;;; in, and goes over a block before the blocks that it leads to; an `else`
;;;; before its `then`, and what follows a `while` or a `for` before the body
;;;; of the loop. So the blocks are kept here as well, with what each leads
;;;; to, for the sake of saying which use rustc would have reported. And of
;;;; the parts of a value that have gone, it holds one against a use of the
;;;; whole: which, hangs on the order that it came to them in, and that is
;;;; kept too (NOTE-MOVE-PATH, FIRST-FOUND).

(in-package :clrust.compiler)

(defstruct (gone (:constructor make-gone (path kind sites)))
  path                                  ; (var step ...)
  kind                                  ; :moved; :uninit for a `let x;` not yet given a value;
                                        ; :here for a part given a value again, where what
                                        ; it is a part of has gone: it has not
  sites)                                ; what moved it out, or the `let`: tells one mistake from another

(defvar *gone* '()
  "Where the code being gone over is: the places with nothing in them, a list
of GONEs; or :DEAD, where the code cannot be reached.")

(defstruct (finding (:constructor make-finding (key path site code message block)))
  key                                   ; what tells this mistake from another: compared as a set
  path                                  ; the place that was used
  site                                  ; the node to point at
  code                                  ; rustc's: "E0382"
  message                               ; a string; or a function that gives one, called when
                                        ; the whole body has been gone over. It may give two
                                        ; values more: what to say beside the mark under SITE,
                                        ; and the notes, ((text . mark) ...): see PLACED-NOTES
  block)                                ; the block of the code that it is in

(defvar *findings* '()
  "The mistakes found in the body being gone over, the latest first: every
use of a place with nothing in it. Which of them are reported is settled when
the whole body has been gone over.")

(defvar *blocks* nil
  "The blocks of the body being gone over, as rustc cuts it up. A vector: for
each block, the blocks that the code can go on to from the end of it, in the
order rustc has them in.")

(defvar *block* 0
  "The block that the code being gone over is in.")

(defvar *roots* '()
  "The blocks that a body starts at: the function's own, and one for each
closure in it, which rustc goes over as a function of its own.")

(defvar *move-paths* '()
  "The places that the body being gone over moves out of or assigns to,
anywhere in it. rustc keeps track of these and of what they are parts of, and
no others: so it names a value that has gone by the nearest of them.")

(defvar *stamps* nil
  "place -> when rustc comes to it, for the places that the body being gone
over moves out of or assigns to, and for what they are parts of: see
NOTE-MOVE-PATH. A place is written here as LONG-PATH has it.")

(defvar *stamp-count* 0
  "The number of the last stamp given out.")

(defvar *early* nil
  "(number . way), while the code being gone over is what rustc lays out when
it comes to a `match`, before it comes to what the arms do: for each way that
an arm can match, the taking of what the pattern binds, and what the arm does
up to its first call. NUMBER tells the `match` from others; WAY counts the
ways, from the first written. See NOTE-MOVE-PATH.")

(defvar *lent* '()
  "The variables that the patterns of the arms being gone over bind, while
what is gone over is the condition of such an arm: they are only lent to it.
See BIND-GUARDED.")

(defvar *site-parts* nil
  "node -> ((what . mark) ...), for the nodes that move several places at
once: each move needs a mark of its own, and the same one every time.")

(defvar *flow-loops* '()
  "(lp breaks continues) for the loops and labeled blocks being gone over:
the places gone at each `break` and `continue` that leaves for it.")

(defvar *flow-body* nil
  "All of what is being gone over, for what is asked about the whole of it.")

(defstruct (taker (:constructor make-taker (depth kind)))
  depth                                 ; how deep in closures its body is
  kind                                  ; :SHARED or :MUT, where it is written for an `Fn` or an
                                        ; `FnMut`, and so can be called again; else NIL
  uses                                  ; (path how), the latest first: what its body does with
                                        ; the places of the code around it
  taken)                                ; once its body has been gone over: the paths of what
                                        ; it takes by value

(defvar *takers* '()
  "The closures whose bodies are being gone over, the innermost first.")

(defvar *closure-facts* nil
  "closure node -> (once . owning), when its body has been gone over. ONCE:
the body gives away something that the closure took, so that calling it uses
it up. OWNING: it took by value something that is not Copy, or borrowed
something to write to, and so is not Copy itself.")

(defvar *closures* nil
  "variable -> the same, for a variable that was given a closure.")

(defvar *wanted-kinds* nil
  "closure node -> :MUT, for a closure written for something of the library's
that wants an `FnMut`.")

;;; ------------------------------------------------------------------
;;; Which types are moved

(defun never-copy-p (ty)
  "Is a value of type TY certainly not Copy?"
  (let ((ty (prune ty)))
    (cond ((tv-p ty) nil)
          ((member ty '(:string :parse-int-error :parse-float-error)) t)
          ((opaque-type-p ty)
           (not (or (member ty *copy-opaque-types*) (member ty '(:path :os-str)))))
          ((atom ty) nil)
          (t (case (car ty)
               (:ref (and (second ty) t))
               ((:box :vec :iter) t)
               ;; (what a channel hands back is Copy if what it would not take is)
               (:std (if (member (second ty) '(send-error try-send-error))
                         (never-copy-p (third ty))
                         (and (find (second ty) *std-generics* :key #'first) t)))
               (:tuple (cl:some #'never-copy-p (cdr ty)))
               ((:array :option) (never-copy-p (second ty)))
               (:result (or (never-copy-p (second ty)) (never-copy-p (third ty))))
               ;; a struct that was not said to be `Copy` is not, whatever it is a
               ;; struct of; one that was, is not where something that it was
               ;; made for had to be, and is not: see COPY-MADE-P
               (:adt (let ((def (find-adt (second ty))))
                       (and def
                            (not (if (cddr ty)
                                     (copy-made-p def (cddr ty) nil)
                                     (adt-copy-p def))))))
               ;; what is only said to be an `Fn(..)`: see FN-TRAIT-MARK
               (:fn (and (fourth ty) t))
               ;; what is only said to be an `impl Shape` is Copy if that says so
               (:dyn (not (copy-type-p ty)))
               (t nil))))))

(defun moved-type-p (ty)
  "Is a value of type TY moved, for certain, when it is taken out of a place?"
  (and (not (ref-type-p (prune ty))) (never-copy-p ty)))

(defun rust-drops-p (ty)
  "Has Rust something to do when a value of type TY goes: memory to give
back, or a `drop` to call? That is not NEVER-COPY-P: a struct of numbers is
not Copy unless it says so, and a `&mut` never is, and there is nothing to do
for either. (Nor is it NEEDS-DROP-P, which is what Lisp has to do: nothing,
for a String.)"
  (let ((ty (prune ty)))
    (cond ((or (tv-p ty) (ref-type-p ty)) nil)
          ((atom ty) (never-copy-p ty))
          (t (case (car ty)
               (:tuple (cl:some #'rust-drops-p (cdr ty)))
               ((:array :option) (rust-drops-p (second ty)))
               (:result (or (rust-drops-p (second ty)) (rust-drops-p (third ty))))
               (:adt (let ((adt (adt-of ty)))
                       (and adt
                            (or (drop-impl-p ty)
                                (cl:some #'rust-drops-p (adt-field-types adt))))))
               (t (never-copy-p ty)))))))

;;; ------------------------------------------------------------------
;;; Places

(defstruct (place (:constructor make-place (root &optional legs)))
  root                                  ; a VAR; a GVAR that is a static; or NIL, for a value in no variable
  legs)                                 ; LEGs, from the root outwards

(defstruct (leg (:constructor make-leg (kind what from to &optional text)))
  kind                                  ; :field :tuple :payload :element :variant :deref :index
  what                                  ; the field; the index; :some, :ok or :err; which element, or :rest;
                                        ; the variant's name; :shared, :mut, :box, :rc or :other; true if
                                        ; the indexing is the language's own (of an array or a slice)
  from                                  ; the type of what the leg starts from
  to                                    ; and of what it arrives at
  text)                                 ; :index -- the variable the index is, if it is one

(defun extend (place &rest legs)
  (make-place (place-root place) (append (place-legs place) legs)))

(defun through-pointers (place ty)
  "PLACE, which holds a value of type TY, and then what the pointers that TY
is made of point at: where auto-deref arrives, to get at a field or an element."
  (let ((ty (prune ty)) (legs '()))
    (loop
      (let ((to (case (type-head ty)
                  (:ref (third ty))
                  (:box (second ty))
                  (t (or (pointee ty) (return))))))
        (push (make-leg :deref (case (type-head ty)
                                 (:ref (if (second ty) :mut :shared))
                                 (:box :box)
                                 (t (if (rc-inner ty) :rc :other)))
                        ty (prune to))
              legs)
        (setf ty (prune to))))
    (if legs
        (apply #'extend place (nreverse legs))
        place)))

(defun expr-place (expr)
  "Where the value of EXPR is, when EXPR is a place expression: a variable,
a field, an element, what a pointer points at. A value in no variable is in
a place too, one with no root."
  (flet ((of (base)
           (through-pointers (if (place-expr-p base) (expr-place base) (make-place nil))
                             (ty-of base))))
    (case (car expr)
      (:path (let ((var (info expr :var)) (gvar (info expr :gvar)))
               (make-place (or var
                               ;; a const is written out again wherever it is named
                               (and gvar (eq (gvar-kind gvar) :static) gvar)))))
      (:field
       (let ((inner (peel (ty-of (second expr)))))
         (extend (of (second expr))
                 (if (info expr :field)
                     (make-leg :field (info expr :field) inner (ty-of expr))
                     (make-leg :tuple (info expr :tuple-index) inner (ty-of expr))))))
      (:index
       (let ((inner (peel (ty-of (second expr)))) (index (third expr)))
         (extend (of (second expr))
                 ;; (a range of an array is not a part of it that is known
                 ;; of: `Index::index` hands it out, as it does with a Vec)
                 (make-leg :index (and (member (type-head inner) '(:array :slice))
                                       (not (info expr :slice))
                                       t)
                           inner (ty-of expr)
                           (and (eq (car index) :path) (info index :var)
                                (var-name (info index :var)))))))
      (:unary
       (let* ((base (third expr))
              (ty (prune (ty-of base)))
              (place (if (place-expr-p base) (expr-place base) (make-place nil))))
         (extend place
                 (make-leg :deref (case (type-head ty)
                                    (:ref (if (second ty) :mut :shared))
                                    (:box :box)
                                    (t (if (rc-inner ty) :rc :other)))
                           ty (ty-of expr)))))
      (t (make-place nil)))))

(defun called-leg-p (leg)
  "Is LEG one that a method does the work of -- `Index::index`, `Deref::deref`
-- and that gives a reference to a value in no variable?"
  (case (leg-kind leg)
    (:index (not (leg-what leg)))
    (:deref (and (member (leg-what leg) '(:rc :other)) t))))

(defun flow-path (place)
  "=> (values path behind). PATH is as much of PLACE as is a variable of the
function's, or a part of one that can be moved out on its own: (var step
...), or NIL if PLACE is not in a variable. A step is a field; the number of
a tuple's element; :DEREF, for what a Box holds; (:element n), for an
array's; (:payload variant what), for what the variant of an enum holds.
BEHIND is true if there is more to PLACE than that: a reference, an Rc or an
index lies between PATH and it, and so the place is not the function's to
move out of."
  (let* ((root (place-root place))
         (path (and (var-p root) (list root)))
         (behind (and root (not (var-p root))))
         (variant nil))
    (dolist (leg (place-legs place))
      (let ((step (ecase (leg-kind leg)
                    (:variant (setf variant (leg-what leg)) nil)
                    (:index (setf behind t) nil)
                    (:deref (if (eq (leg-what leg) :box) :deref (progn (setf behind t) nil)))
                    (:payload (prog1 (list :payload variant (leg-what leg)) (setf variant nil)))
                    ((:field :tuple)
                     (if variant
                         (prog1 (list :payload variant (leg-what leg)) (setf variant nil))
                         (leg-what leg)))
                    (:element (list :element (leg-what leg))))))
        (when (and step path (not behind))
          (setf path (append path (list step))))))
    (values path behind)))

(defun prefix-p (a b)
  "Is the path A the path B, or what B is a part of?"
  (and (<= (length a) (length b)) (equal a (subseq b 0 (length a)))))

(defun path-string (path)
  "PATH as rustc writes it in a message; NIL if it goes into the variant of
an enum, which rustc has no words for. A `*` is written only where nothing
comes after it: `(*b).name` is `b.name`."
  (let* ((steps (cdr path))
         (solid (position :deref steps :test-not #'eq :from-end t))
         (text (var-name (car path)))
         (stars 0))
    (loop for step in steps
          for i from 0
          do (cond ((eq step :deref) (when (or (null solid) (> i solid)) (incf stars)))
                   ((integerp step) (setf text (format nil "~A.~D" text step)))
                   ((not (consp step)) (setf text (format nil "~A.~A" text (field-name step))))
                   ((eq (car step) :element) (setf text (format nil "~A[..]" text)))
                   (t (return-from path-string nil))))
    (concatenate 'string (make-string stars :initial-element #\*) text)))

(defun describe-place (place &optional (positional t))
  "PLACE as rustc writes it in a message, or NIL if it is in no variable. A
`*` is written only where there is nothing after it: `(*r).name` is `r.name`.
Without POSITIONAL, the fields of a tuple struct are left out, as rustc
leaves them out where it says what cannot be moved."
  (let ((root (place-root place)) (legs (place-legs place)))
    (when root
      (let* ((solid (position-if-not (lambda (leg) (member (leg-kind leg) '(:deref :variant)))
                                     legs :from-end t))
             (text (if (var-p root) (var-name root) (gvar-name root)))
             (stars 0))
        (loop for leg in legs
              for i from 0
              do (ecase (leg-kind leg)
                   (:deref (when (or (null solid) (> i solid)) (incf stars)))
                   (:variant)
                   (:field (let ((name (field-name (leg-what leg))))
                             (when (or positional (not (digit-char-p (char name 0))))
                               (setf text (format nil "~A.~A" text name)))))
                   (:tuple (setf text (format nil "~A.~D" text (leg-what leg))))
                   (:payload (when positional (setf text (format nil "~A.0" text))))
                   (:element (setf text (format nil "~A[..]" text)))
                   (:index (setf text (format nil "~A[~A]" text (or (leg-text leg) "_"))))))
        (concatenate 'string (make-string stars :initial-element #\*) text)))))

(defun move-problem (place)
  "Why what is at PLACE cannot be moved out of it: (values code message), as
rustc has them. NIL if it can be."
  (let* ((legs (place-legs place))
         (root (place-root place))
         (call (find-if #'called-leg-p legs :from-end t)))
    (flet ((out-of (fmt &rest args)
             (values "E0507" (format nil "cannot move out of ~?" fmt args)))
           (interior (ty)
             (values "E0508" (format nil "cannot move out of type `~A`, a non-copy ~:[slice~;array~]"
                                     (type-string ty) (eq (type-head ty) :array))))
           (interior-p (ty) (member (type-head (prune ty)) '(:array :slice))))
      (cond
        ;; what an Rc or an index gives is a reference to a value in no variable
        (call
         (cond ((interior-p (leg-to call)) (interior (prune (leg-to call))))
               ((eq (leg-kind call) :index) (out-of "index of `~A`" (type-string (leg-from call))))
               ((eq (leg-what call) :rc) (out-of "an `Rc`"))
               (t (out-of "dereference of `~A`" (type-string (leg-from call))))))
        ((and root (not (var-p root)))
         (if legs
             (out-of "`~A` as `~A` is a static item" (describe-place place) (gvar-name root))
             (out-of "static item `~A`" (gvar-name root))))
        ;; (whatever part of it: rustc names the variable)
        ((member root *lent*) (out-of "`~A` in pattern guard" (var-name root)))
        (t
         (dolist (leg legs nil)
           (let ((from (prune (leg-from leg))))
             (ecase (leg-kind leg)
               ((:variant :tuple))
               (:deref
                (unless (eq (leg-what leg) :box)
                  (let ((text (describe-place place nil))
                        (variant (find :variant legs :key #'leg-kind))
                        (mut (eq (leg-what leg) :mut)))
                    (return
                      (cond ((interior-p (leg-to leg)) (interior (prune (leg-to leg))))
                            ((null text) (out-of "a ~:[shared~;mutable~] reference" mut))
                            (variant
                             (out-of "`~A` as enum variant `~A` which is behind a ~:[shared~;mutable~] reference"
                                     text (leg-what variant) mut))
                            (t (out-of "`~A` which is behind a ~:[shared~;mutable~] reference"
                                       text mut)))))))
               (:index (return (interior from)))
               (:element (unless (eq (type-head from) :array) (return (interior from))))
               ((:field :payload)
                (when (drop-impl-p from)
                  (return (values "E0509"
                                  (format nil "cannot move out of type `~A`, which implements the `Drop` trait"
                                          (type-string from))))))))))))))

;;; ------------------------------------------------------------------
;;; Errors

(defun expr-start (node)
  "Where NODE begins in the text, (line . col). What comes after the first
part of an expression -- `.name`, `[i]`, `(..)`, an operator -- has its place
where that is written; rustc points at where the whole of it begins."
  (let ((first (and (not (gethash node *parenthesized*))
                    (case (car node)
                      ((:field :index :method-call :call :try :cast :assign) (second node))
                      ((:binary :op-assign) (third node))))))
    (or (and (consp first) (expr-start first))
        (node-loc node))))

(defun same-set-p (a b)
  (null (set-exclusive-or a b)))

(defun new-block ()
  "A block of the body being gone over, that leads nowhere yet."
  (vector-push-extend '() *blocks*))

(defun edge (from to)
  "From the end of the block FROM the code can go on to the block TO."
  (setf (aref *blocks* from) (append (aref *blocks* from) (list to))))

(defun cut ()
  "The code does not go on from here."
  (setf *gone* :dead
        *block* (new-block)))

(defun block-order ()
  "A vector: for each block, where it comes in the order that rustc goes over
the blocks in. A block comes before the blocks that it leads to, and of those
the first comes before the others: but what several of them lead to comes
after them all. (That is reverse postorder, and how rustc gets it: go as deep
as can be along the last way out of each block, and note a block when all its
ways out have been tried; then read the notes backwards.)"
  (let ((seen (make-array (length *blocks*) :initial-element nil))
        (order (make-array (length *blocks*) :initial-element nil))
        (count 0))
    (dolist (root (reverse *roots*) order)
      (let ((done '()))
        (labels ((visit (b)
                   (unless (aref seen b)
                     (setf (aref seen b) t)
                     (dolist (next (reverse (aref *blocks* b))) (visit next))
                     (push b done))))
          (visit root))
        (dolist (b done)
          (setf (aref order b) (incf count)))))))

(defun note-finding (key path site code message)
  "A mistake at SITE: see FINDING."
  (unless (eq *gone* :dead)
    (push (make-finding key path site code message *block*) *findings*)))

(defun settled-findings ()
  "The mistakes to report, the latest first. Of those that come of the same
thing -- of the same move, say -- rustc keeps the first that it finds; unless
a later one is about a place that is neither the first's nor what that is a
part of, and then it keeps that one."
  (let* ((order (block-order))
         (kept '()))
    ;; (what some of them come of could not be said until now: see USE-OF-GONE)
    (dolist (finding *findings*)
      (when (functionp (finding-key finding))
        (setf (finding-key finding) (funcall (finding-key finding)))))
    (flet ((turn (finding)
             (or (aref order (finding-block finding)) most-positive-fixnum)))
      (dolist (new (stable-sort (reverse *findings*) #'< :key #'turn) kept)
        (let ((old (find (finding-key new) kept :key #'finding-key :test #'same-set-p)))
          (cond ((null old) (push new kept))
                ((prefix-p (finding-path new) (finding-path old)))
                (t (setf kept (cons new (remove old kept))))))))))

(defun mark-node (mark)
  "The node that MARK was made for: MARK is what a move is known by, or the
`let` of a variable that was given no value."
  (if (keywordp (car mark)) mark (car mark)))

(defun called-mark-p (mark)
  "Is MARK that of a call, which took what it called? (As it is made where
an `FnOnce` is called; or kept of one, for the prompt: see KEEP-PROMPT-MOVES.)"
  (eq (second mark) :called))

(defun mark-loc (mark)
  "Where in the text MARK is, (line . col): NIL if it is in text that is not
at hand any more, a line typed at the prompt before this one."
  (let ((node (mark-node mark)))
    (case (car node)
      (:earlier nil)
      (:let (node-loc (second node)))
      (t (expr-start node)))))

(defun placed-notes (notes)
  "NOTES, each (text . mark) with the mark of what it is about, or NIL: as
COMPILE-ERROR wants them. Those about a place in the text come first, in the
order of their places."
  (let ((placed '()) (plain '()))
    (loop for (text . mark) in notes
          for loc = (and mark (mark-loc mark))
          do (if loc
                 (pushnew (list text (car loc) (cdr loc)) placed :test #'equal)
                 (pushnew (list text) plain :test #'equal)))
    (append (stable-sort (nreverse placed)
                         (lambda (a b)
                           (or (< (second a) (second b))
                               (and (= (second a) (second b)) (< (third a) (third b))))))
            (nreverse plain))))

(defun moved-notes (gone partly at &optional mark)
  "What there is to say of GONE, a place found empty by the code at AT
because it was moved out of: where that was done, and why it left nothing
behind. The words are rustc's. PARTLY: it is a part of what was asked for.
MARK: what the code at AT is known by, where that is a move itself and needs
no telling of."
  (let* ((path (gone-path gone))
         (name (path-string path))
         (here (expr-start at))
         (called nil)
         (notes '()))
    (dolist (site (gone-sites gone))
      (unless (eq site mark)
        (let* ((node (mark-node site))
               (by-call (called-mark-p site))
               (loc (mark-loc site))
               ;; what is moved further on than here got here by a loop
               (again (and loc here
                           (or (> (car loc) (car here))
                               (and (= (car loc) (car here)) (> (cdr loc) (cdr here)))))))
          (when by-call (setf called t))
          (push (cond ((eq (car node) :earlier)
                       (list (cond (by-call (format nil "`~A` moved due to a call in an earlier line"
                                                    name))
                                   (partly "value partially moved by an earlier line")
                                   (t "value moved by an earlier line"))))
                      (t (cons (format nil "~A~:[~;, in previous iteration of loop~]"
                                       (cond (by-call (format nil "`~A` moved due to this call" name))
                                             ((eq (car node) :closure) "value moved into closure here")
                                             (partly "value partially moved here")
                                             (t "value moved here"))
                                       again)
                               site)))
                notes))))
    (let ((ty (path-type-of path)))
      (push (list (cond (called
                         "this value implements `FnOnce`, which causes it to be moved when called")
                        ;; (what the library has rustc say of its `Rc`: see USE-OF-GONE)
                        ((shared-pointer-p (car path))
                         (format nil "consider using `~A::clone`" (shared-pointer-p (car path))))
                        ((eq (type-head ty) :fn)
                         (format nil "move occurs because `~A` is a closure that does not implement ~
                                      the `Copy` trait"
                                 name))
                        (t (format nil "~:[move~;partial move~] occurs because ~:[value~;`~:*~A`~] has ~
                                        type `~A`, which does not implement the `Copy` trait"
                                   partly name (type-string ty)))))
            notes))
    (nreverse notes)))

(defun unset-notes (gone)
  "What there is to say of GONE, a variable that was given no value."
  (loop for site in (gone-sites gone)
        collect (if (eq (car (mark-node site)) :earlier)
                    (list "binding declared by an earlier line, and left uninitialized")
                    (cons "binding declared here but left uninitialized" site))))

(defun finding-error (finding)
  (let ((loc (expr-start (finding-site finding)))
        (message (finding-message finding)))
    (multiple-value-bind (message label notes) (if (functionp message) (funcall message) message)
      (loc-error loc message
                     :code (finding-code finding) :label label :notes (placed-notes notes)))))

(defun keep-move-errors (errors)
  "ERRORS, the latest first, were found in a part of the program whose errors
were kept apart: they are errors of the program."
  (when errors
    (if (eq *move-errors* :signal)
        (error (car (last errors)))
        (setf (car *move-errors*) (append errors (car *move-errors*))))))

(defun report-move-errors ()
  "Signal the errors that going over the program's moves found, if any did:
as one error, the first where the program is first wrong."
  (let ((errors (and (consp *move-errors*) (car *move-errors*))))
    ;; of a name that nothing was found for where compile_error! left what a
    ;; name means in doubt, rustc says nothing: there is that to say instead
    (setf errors (remove-if #'compile-error-unsaid-p errors))
    ;; who may name the fields of a struct that is made or taken apart is the
    ;; last thing rustc asks, and only of a program with nothing else wrong
    (when (cl:some (lambda (e) (not (equal (compile-error-code e) "E0451"))) errors)
      (setf errors (remove "E0451" errors :key #'compile-error-code :test #'equal)))
    (when errors
      (setf (car *move-errors*) '())
      (let ((errors (stable-sort (remove-duplicates (reverse errors) :test #'same-compile-error-p
                                                                     :from-end t)
                                 (lambda (a b)
                                   (flet ((place (e)
                                            ;; (the program's own file is before those of its modules)
                                            (list (or (position (compile-error-source e) *module-files*
                                                                :test #'equal)
                                                      -1)
                                                  (or (compile-error-line e) 0)
                                                  (or (compile-error-col e) 0))))
                                     (loop for x in (place a)
                                           for y in (place b)
                                           do (cond ((< x y) (return t))
                                                    ((> x y) (return nil)))))))))
        (setf (compile-error-more (first errors)) (rest errors))
        (error (first errors))))))

(defun site-part (node what)
  "The mark of what NODE does to WHAT, one of several things that it moves."
  (or (cdr (assoc what (gethash node *site-parts*) :test #'equal))
      (let ((mark (list node what)))
        (push (cons what mark) (gethash node *site-parts*))
        mark)))

;;; ------------------------------------------------------------------
;;; What is done with a place

(defun note-closure-use (path how)
  "Inside a closure: PATH, if it is a place of the code around it, is one of
the things the closure takes. (And what the closure takes is used, in turn,
where the closure is made: so a closure around that one hears of it too.)"
  (let ((taker (first *takers*)))
    (when (and taker (< (var-depth (car path)) (taker-depth taker)))
      (push (list path how) (taker-uses taker)))))

(defun note-write (expr)
  "Inside a closure: the place EXPR is written to, or lent to be. If it is a
place of the code around the closure, the closure borrows it for itself
alone, and so cannot be Copy."
  (when *takers*
    (let ((path (flow-path (expr-place expr))))
      (when path (note-closure-use path :write)))))

(defun keeper-of (path)
  "The closure being gone over that keeps what is at PATH, a place of the
code around it: one written where an `Fn` or an `FnMut` is wanted. It may be
called again, and so what it took has to be in it still when it has run. NIL
if nothing keeps it."
  (let ((taker (first *takers*)))
    (and taker (taker-kind taker)
         (< (var-depth (car path)) (taker-depth taker))
         taker)))

(defun note-kept (taker path site &optional (mark site))
  "The code at SITE moves what is at PATH out of TAKER, a closure that keeps
it: see KEEPER-OF. MARK tells this move from another. The words are rustc's:
where the closure took more than PATH, something that PATH is a part of, they
say so."
  (note-finding (list mark :stays) nil site "E0507"
                (lambda ()
                  (let ((whole (find-if (lambda (taken) (prefix-p taken path)) (taker-taken taker))))
                    (format nil "cannot move out of `~A`, ~@[as `~A` is ~]a captured variable ~
                                 in an `~:[Fn~;FnMut~]` closure"
                            (path-string path)
                            (and whole (not (equal whole path)) (path-string whole))
                            (eq (taker-kind taker) :mut))))))

(defun assigned-elsewhere-p (var use)
  "Is VAR given a value somewhere in the body, by an assignment that USE is
not a part of?"
  (let ((found nil))
    (labels ((holds-p (tree)
               (or (eq tree use)
                   (and (consp tree)
                        (loop for cell = tree then (cdr cell)
                              while (consp cell)
                              thereis (holds-p (car cell))))))
             (walk (tree)
               (when (consp tree)
                 (when (and (member (car tree) '(:assign :op-assign))
                            (let ((lhs (if (eq (car tree) :assign) (second tree) (third tree))))
                              (and (consp lhs) (eq (car lhs) :path) (eq (info lhs :var) var)))
                            (not (holds-p tree)))
                   (setf found t))
                 (let ((expansion (and (keywordp (car tree)) (info tree :expansion))))
                   (when expansion (walk expansion)))
                 (loop for cell = tree then (cdr cell)
                       while (consp cell)
                       do (walk (car cell))))))
      (walk *flow-body*))
    found))

(defun nearest-move-path (path)
  "As much of PATH as rustc keeps track of: see *MOVE-PATHS*."
  (or (loop for n from (length path) above 1
            for part = (subseq path 0 n)
            when (member part *move-paths* :test #'prefix-p) return part)
      (list (car path))))

(defun long-path (path)
  "PATH with a step of its own for the variant of an enum, before the step
for what the variant holds: as rustc keeps track of places."
  (cons (car path)
        (loop for step in (cdr path)
              if (and (consp step) (eq (car step) :payload))
                collect (list :variant (second step)) and collect (list :held (third step))
              else collect step)))

(defun stamp< (a b)
  "Does rustc come to what has the stamp A before what has B? A stamp is a
list of numbers, and the first that differs decides."
  (loop for x in a
        for y in b
        do (cond ((< x y) (return t))
                 ((> x y) (return nil)))
        finally (return nil)))

(defun note-move-path (path)
  "The code being gone over moves out of the place PATH, or gives it a value.
rustc keeps track of such a place from where it first comes to one, and of
what the place is a part of from then at the latest. It comes to them as it
has the function laid out: in the order written, but for a `match`, where
what is under *EARLY* is laid out before the rest, and the last way to match
before the others."
  (pushnew path *move-paths* :test #'equal)
  (let ((long (long-path path))
        (stamp (if *early*
                   (list (car *early*) (- (cdr *early*)) (incf *stamp-count*))
                   (list (incf *stamp-count*)))))
    (loop for n from 2 to (length long)
          for part = (subseq long 0 n)
          for old = (gethash part *stamps*)
          do (when (or (null old) (stamp< stamp old))
               (setf (gethash part *stamps*) stamp)))))

(defun block-over ()
  "From here on the code being gone over is in a block that rustc lays out
when it comes to it: see *EARLY*."
  (setf *early* nil))

(defun first-found (path parts)
  "Of PARTS, the GONEs for parts of the place PATH, the one that rustc holds
against a use of the whole. It looks through the places it keeps track of:
the parts of PATH, from the one it came to last to the one it came to first;
then the parts of each of those in turn, beginning with the first it came to."
  (labels ((stamp (node) (or (gethash node *stamps*) '(0)))
           (place (gone) (long-path (gone-path gone)))
           (visit (base parts)
             (let ((families '()))
               (dolist (gone parts)
                 (let* ((node (subseq (place gone) 0 (1+ (length base))))
                        (family (assoc node families :test #'equal)))
                   (if family
                       (push gone (cdr family))
                       (push (list node gone) families))))
               (setf families (stable-sort families
                                           (lambda (a b) (stamp< (stamp (car b)) (stamp (car a))))))
               (or (loop for (node . gones) in families
                           thereis (find node gones :key #'place :test #'equal))
                   (loop for (node . gones) in (reverse families)
                           thereis (visit node gones))))))
    (visit (long-path path) parts)))

(defun nearest-entry (gones path)
  "Of GONES, what speaks for the place PATH: the one for PATH itself, or else
for the nearest thing that PATH is a part of. NIL if none does."
  (let ((found nil))
    (dolist (g gones found)
      (when (and (prefix-p (gone-path g) path)
                 (or (null found) (> (length (gone-path g)) (length (gone-path found)))))
        (setf found g)))))

(defun nearest-gone (gones path)
  "The GONE of GONES that says there is nothing at the place PATH; NIL if
what was put there is there."
  (let ((found (nearest-entry gones path)))
    (and found (not (eq (gone-kind found) :here)) found)))

(defun shared-pointer-p (var)
  "Is the variable VAR an `Rc`, or an `Arc`? => its name, \"Rc\" or \"Arc\".
Of one that is used after it was moved rustc says what the library tells it
to, in place of its own words."
  (let ((ty (prune (var-type var))))
    (and (rc-inner ty)
         (if (eq (second ty) 'arc) "Arc" "Rc"))))

(defun use-of-gone (gone path how site &optional parts mark)
  "The code at SITE does HOW with the place PATH, and GONE says that there is
nothing there. Or GONE is NIL, and parts of what is there have gone: PARTS has
the GONEs for those, and which of them rustc holds against the use is settled
once the body has been gone over (FIRST-FOUND). MARK is what the code is
known by, if it moves what is there."
  (if (and gone (eq (gone-kind gone) :uninit))
      (let* ((var (car path))
             ;; a name that some alternatives of a pattern bind and others do
             ;; not (see BIND-PATTERN): and in the pattern's own `if`, where
             ;; rustc has other words for it
             (partly (loop for mark in (gone-sites gone)
                           thereis (eq (car (mark-node mark)) :p-bind)))
             (in-guard (and partly (member var *lent*) t)))
        ;; (rustc's words: it is "possibly" so wherever the variable is given
        ;; a value at all, whichever way the code gets here)
        (note-finding (gone-sites gone) (list var) site "E0381"
                      (lambda ()
                        (let ((state (cond (in-guard
                                            "isn't initialized on any path leading to this point")
                                           ((or partly (assigned-elsewhere-p var site))
                                            "is possibly-uninitialized")
                                           (t "isn't initialized"))))
                          (values (format nil "used binding `~A` ~A" (var-name var) state)
                                  (format nil "`~A` used here but it ~A" (var-name var) state)
                                  (unset-notes gone))))))
      (let ((noun (if (eq how :borrow) "borrow" "use"))
            (stamps *stamps*)
            (found gone))
        (flet ((the-gone ()
                 (or found
                     (setf found (let ((*stamps* stamps)) (first-found path parts))))))
          (note-finding (if gone (gone-sites gone) (lambda () (gone-sites (the-gone))))
                        path site "E0382"
                        (lambda ()
                          (let* ((gone (the-gone))
                                 ;; (all of what a Box holds is the Box, to rustc)
                                 (partly (and parts (not (equal (cdr (gone-path gone)) '(:deref))))))
                            (values (if (shared-pointer-p (car path))
                                        ;; (the library has rustc say this of its `Rc`)
                                        (format nil "the type `~A` does not implement `Copy`"
                                                (shared-pointer-p (car path)))
                                        (format nil "~A of ~:[~;partially ~]moved value~@[: `~A`~]"
                                                noun partly
                                                (path-string (if parts path (nearest-move-path path)))))
                                    ;; a move that finds what it moved gone: a loop came round
                                    (if (and mark (member mark (gone-sites gone)))
                                        "value moved here, in previous iteration of loop"
                                        (format nil "value ~:[used~;borrowed~] here after ~:[~;partial ~]move"
                                                (eq how :borrow) partly))
                                    (moved-notes gone partly site mark)))))))))

(defun gone-under (path)
  "The GONEs for the parts of the place PATH that have gone, the whole of
which has not. (And for what was put back in a part that had gone: no matter,
FIRST-FOUND comes to the part before it comes to that.)"
  (remove-if-not (lambda (g) (proper-prefix-p path (gone-path g))) *gone*))

(defun use-path (path behind how site &optional (mark site) (taken how))
  "The code at SITE does something with the place that lies BEHIND the place
PATH, or is PATH itself. HOW: :MOVE, it takes what is there, for good; :USE,
it reads it; :BORROW, it borrows it. (Nothing is moved from behind a place:
USE-OF has refused that.) MARK is what a move is known by. TAKEN is what a
closure that the code is in takes the place for, where that is not HOW: a
move that the closure is refused is still why it took the place."
  (when path
    ;; (what a closure takes, and what rustc has a name for, do not hang on
    ;; whether the code is ever reached)
    (when *takers* (note-closure-use path (if behind :use taken)))
    (when (eq how :move)
      (note-move-path path))
    (unless (eq *gone* :dead)
      ;; (parts gone, and the place behind them: that is an array asked for
      ;; an element, and READ-INDEXED has found it first)
      (let* ((over (nearest-gone *gone* path))
             (under (and (not over) (gone-under path))))
        (let ((mark (and (eq how :move) mark)))
          (cond (over (use-of-gone over path how site nil mark))
                (under (use-of-gone nil path how site under mark)))))
      (when (eq how :move)
        (setf *gone* (cons (make-gone path :moved (list mark))
                           (remove-if (lambda (g) (prefix-p path (gone-path g))) *gone*)))))))

(defun read-indexed (expr)
  "EXPR asks an array for an element by number, and that reads the array
where it is. So if the array is a place of the function's own, what a pattern
moved out of it is found gone, whatever is done with the element. (An array
that has gone altogether is found so by that.)"
  (let ((base (second expr)))
    (when (and (place-expr-p base)
               (eq (type-head (peel (ty-of base))) :array)
               (not (eq *gone* :dead)))
      (multiple-value-bind (path behind) (flow-path (through-pointers (expr-place base) (ty-of base)))
        (let ((under (and path (not behind) (gone-under path))))
          (when under (use-of-gone nil path :use expr under)))))))

(defun flow-within (expr)
  "Go over what is worked out on the way to the place EXPR: an index, or a
call that it is a part of the result of."
  (flet ((base (expr) (if (place-expr-p expr) (flow-within expr) (flow expr))))
    (case (car expr)
      (:field (base (second expr)))
      (:unary
       (base (third expr))
       ;; (what is not a reference or a Box is asked for what it points at)
       (unless (member (type-head (prune (ty-of (third expr)))) '(:ref :box))
         (block-over)))
      (:index
       (base (second expr))
       (let ((index (third expr)))
         (cond ((eq (car index) :range)
                (when (second index) (flow (second index)))
                (when (third index) (flow (third index))))
               (t (flow index))))
       (read-indexed expr)
       ;; (the index is checked, or a method is asked for the element)
       (block-over)))))

(defun use-of (place how site &key (stays site) (mark site))
  "The code at SITE does HOW with what is at PLACE: see USE-PATH. What cannot
be moved out of where it is, is not: that is an error, at STAYS."
  (multiple-value-bind (path behind) (flow-path place)
    (let ((taken how))
      (when (eq how :move)
        (multiple-value-bind (code message) (move-problem place)
          (cond (code
                 ;; (once for an expression, however many of its parts a pattern
                 ;; takes. A closure that this is in takes the place as it would
                 ;; if it could be moved out of: see CLOSURE-TAKES)
                 (note-finding (list stays :stays) nil stays code message)
                 (setf how :use))
                ;; (what lies behind something cannot be moved out of it,
                ;; and was refused just now)
                ((and path (keeper-of path))
                 (note-kept (keeper-of path) path stays)
                 (setf how :use)))))
      ;; `v[0]` and `*rc` are calls, and what is called borrows `v` and `rc`
      (when (and (eq how :use) (find-if #'called-leg-p (place-legs place)))
        (setf how :borrow)
        (when (eq taken :use) (setf taken :borrow)))
      (use-path path behind how site mark taken))))

;;; What is known of a closure that is in a variable: see *CLOSURES*.

(defun closure-in (expr)
  "What is known of the closure that the expression EXPR gives: one written
out, or the variable that one was given to."
  (case (car expr)
    (:closure (gethash expr *closure-facts*))
    (:path (let ((var (info expr :var)))
             (and var (gethash var *closures*))))))

(defun used-up-by-call-p (callee)
  "Does calling CALLEE use it up?"
  (or (fn-once-type-p (ty-of callee))
      (car (closure-in callee))))

(defun taken-by-use-p (expr)
  "Is what is at the place EXPR moved out of it, for certain, by being used?"
  (or (moved-type-p (ty-of expr))
      (cdr (closure-in expr))))

(defun path-taken-by-use-p (path)
  "The same for the place PATH."
  (or (moved-type-p (path-type-of path))
      (and (null (cdr path))
           (cdr (gethash (car path) *closures*)))))

(defun asked-part (expr)
  "The part of the place expression EXPR that a `*` written in it asks for
what it points at: `page` in `*page` or in `(*page).len`, where `page` is an
Rc or a guard, and so is borrowed for the asking. That is where rustc points
when it finds it gone. NIL if there is no such part; the first to be asked,
if there are several."
  (let ((base (case (car expr)
                ((:field :index) (second expr))
                (:unary (and (eq (second expr) :deref) (third expr))))))
    (and base
         (or (and (place-expr-p base) (asked-part base))
             (and (eq (car expr) :unary)
                  (not (member (type-head (prune (ty-of base))) '(:ref :box)))
                  base)))))

(defun use-place (expr how &optional (site expr))
  (flow-within expr)
  (use-of (expr-place expr) how (or (asked-part expr) site) :stays site :mark site))

(defun declare-var (var)
  "VAR is a variable from here on, with a value."
  (unless (eq *gone* :dead)
    (setf *gone* (remove var *gone* :key (lambda (g) (car (gone-path g)))))))

(defun assign-place (lhs)
  "The place LHS is given a value. A part of something can be given one only
where the whole of it is: rustc looks at each step of the way to the place,
from the last back to the first."
  (flow-within lhs)
  (note-write lhs)
  (let ((place (expr-place lhs)))
    (multiple-value-bind (path behind) (flow-path place)
      (cond ((null path))
            ;; what is behind a reference or an index is written where it is:
            ;; the way there is read
            (behind (use-of place :use (or (asked-part lhs) lhs)))
            (t
             (note-move-path path)
             (unless (eq *gone* :dead)
               (flet ((gone-over (part)
                        ;; the most that has gone, of what PART is a part of.
                        ;; (What was put back is a part of something that has
                        ;; gone, which is more.)
                        (let ((found nil))
                          (dolist (g *gone* found)
                            (when (and (prefix-p (gone-path g) part)
                                       (or (null found)
                                           (< (length (gone-path g)) (length (gone-path found)))))
                              (setf found g))))))
                 (loop for i from (1- (length path)) downto 1
                       for step = (nth i path)
                       for base = (subseq path 0 i)
                       for gone = (gone-over base)
                       do (cond ((eq step :deref)
                                 ;; `*b = 1` wants the Box to be there
                                 (when gone (use-of-gone gone base :use lhs))
                                 (return))
                                ((null gone))
                                (t
                                 ;; `p.name = s` wants a `p`: what is said to be
                                 ;; missing is as much of it as is, short of
                                 ;; what a Box holds
                                 (let* ((gone gone) ; (what is said of it is worked out later)
                                        (box (position :deref base :from-end t))
                                        (missing (subseq base 0 (max (length (gone-path gone))
                                                                     (if box (1+ box) 1)))))
                                   (if (eq (gone-kind gone) :uninit)
                                       (note-finding
                                        (gone-sites gone) (list (car path)) lhs "E0381"
                                        (lambda ()
                                          (values (format nil "partially assigned binding `~A` isn't ~
                                                               fully initialized"
                                                          (path-string missing))
                                                  (format nil "`~A` partially assigned here but it ~
                                                               isn't fully initialized"
                                                          (path-string missing))
                                                  (unset-notes gone))))
                                       (note-finding
                                        (gone-sites gone) base lhs "E0382"
                                        (lambda ()
                                          (values (format nil "assign to part of moved value: `~A`"
                                                          (path-string missing))
                                                  "value partially assigned here after move"
                                                  (moved-notes gone nil lhs))))))))))
               (setf *gone* (remove-if (lambda (g) (prefix-p path (gone-path g))) *gone*))
               ;; given a value where what it is a part of has gone: that is an
               ;; error, said above, and the part is there again. (Elsewhere
               ;; there is nothing to say that it is, and nothing is said.)
               (when (nearest-gone *gone* path)
                 (push (make-gone path :here nil) *gone*))))))))

;;; ------------------------------------------------------------------
;;; Ways through the code

(defun join (a b)
  "The places gone where the ways that leave A and B gone meet: those gone
on either. What has gone on one way went, on the other, with whatever it is
a part of there; or it is there."
  (cond ((eq a :dead) b)
        ((eq b :dead) a)
        (t (flet ((met (g other)
                    (let ((same (nearest-entry other (gone-path g))))
                      (cond ((or (null same) (eq (gone-kind same) :here)) g) ; there, on the other way
                            ;; given a value again on this way, and gone on the other: gone
                            ((eq (gone-kind g) :here)
                             (make-gone (gone-path g) (gone-kind same) (gone-sites same)))
                            ;; moved on one way and never given a value on the other: moved
                            ((not (eq (gone-kind g) (gone-kind same)))
                             (if (eq (gone-kind g) :moved)
                                 g
                                 (make-gone (gone-path g) :moved (gone-sites same))))
                            ((same-set-p (gone-sites g) (gone-sites same)) g)
                            (t (make-gone (gone-path g) (gone-kind g)
                                          (union (gone-sites g) (gone-sites same))))))))
             (let ((result '()))
               (dolist (g a)
                 (push (met g b) result))
               (dolist (g b)
                 (unless (find (gone-path g) a :key #'gone-path :test #'equal)
                   (push (met g a) result)))
               (nreverse result))))))

(defun same-gone-p (a b)
  "Do A and B say the same places are gone?"
  (or (and (eq a :dead) (eq b :dead))
      (and (listp a) (listp b)
           (flet ((within (x y)
                    (every (lambda (g)
                             (let ((h (find (gone-path g) y :key #'gone-path :test #'equal)))
                               (and h (eq (gone-kind g) (gone-kind h))
                                    (same-set-p (gone-sites g) (gone-sites h)))))
                           x)))
             (and (within a b) (within b a))))))

(defmacro flow-ways (&body ways)
  "Go over each of WAYS from where the code is now; they meet afterwards."
  (let ((start (gensym "START")) (met (gensym "MET")))
    `(let ((,start *gone*) (,met :dead))
       ,@(loop for way in ways
               collect `(progn (setf *gone* ,start)
                               ,way
                               (setf ,met (join ,met *gone*))))
       (setf *gone* ,met))))

(defun flow-loop (lp turn)
  "Go over a loop. TURN goes over one turn of it, from the block that every
turn starts in. It is given the block that the code goes on in after the
loop, and returns the places gone where the loop is left because it is over,
if it can be (:DEAD if not)."
  (let* ((entry *gone*) (findings *findings*) (roots *roots*)
         (head (new-block))
         (exit (new-block))
         (made (fill-pointer *blocks*)))
    (block-over)
    (edge *block* head)
    (flet ((once (start)
             ;; (of an earlier time through, nothing is kept)
             (setf (fill-pointer *blocks*) made
                   (aref *blocks* head) '()
                   (aref *blocks* exit) '()
                   *findings* findings
                   *roots* roots)
             (let ((frame (list lp '() '() exit head)))
               (setf *gone* start
                     *block* head)
               (let* ((over (let ((*flow-loops* (cons frame *flow-loops*))) (funcall turn exit)))
                      (again (reduce #'join (third frame) :initial-value *gone*)))
                 (edge *block* head)
                 (values again (reduce #'join (second frame) :initial-value over))))))
      (multiple-value-bind (again left) (once entry)
        (let ((start (join entry again)))
          (unless (same-gone-p start entry)
            ;; an earlier turn moved something: what the first time through
            ;; found is found again, with whatever comes of that
            (setf left (nth-value 1 (once start))))
          (setf *gone* left
                *block* exit))))))

(defun leave-for (node slot)
  "NODE is a `break` or a `continue`: the code goes on somewhere else, after
the loop or at the head of it. (And not from here: FLOW sees to that, as it
does after whatever has the type `!`.)"
  (let ((frame (assoc (info node :lp) *flow-loops*)))
    (when frame
      (push *gone* (nth slot frame))
      (let ((to (nth (+ slot 2) frame)))
        (when to (edge *block* to))))))

(defun flow-condition (condition then else)
  "Go over CONDITION, which decides where the code goes on: in the block
THEN if it holds, in ELSE if it does not. As rustc has it, `a && b`, `a || b`
and `!a` are not worked out to a `bool` first: each part of them decides. So
what is gone where the condition holds is one thing, and what is gone where
it does not is another: => (values held failed). The right side of an `&&` is
come to only where the left side held, and that of an `||` only where it did
not."
  (cond ((and (eq (car condition) :binary) (member (second condition) '(:and :or)))
         (destructuring-bind (op lhs rhs) (cdr condition)
           (let ((more (new-block)) (both (eq op :and)))
             (multiple-value-bind (held failed)
                 (if both
                     (flow-condition lhs more else)
                     (flow-condition lhs then more))
               (setf *gone* (if both held failed)
                     *block* more)
               (multiple-value-bind (held-after failed-after) (flow-condition rhs then else)
                 (if both
                     (values held-after (join failed failed-after))
                     (values (join held held-after) failed-after)))))))
        ((and (eq (car condition) :unary) (eq (second condition) :not)
              (eq (prune (ty-of (third condition))) :bool))
         (multiple-value-bind (held failed) (flow-condition (third condition) else then)
           (values failed held)))
        (t (flow condition)
           (block-over)
           (edge *block* else)
           (edge *block* then)
           (values *gone* *gone*))))

(defun flow-matched (matched otherwise)
  "From the block that the code is in it goes on in the block MATCHED where
a pattern matches, and in OTHERWISE where it does not: and that way round,
where an `if` has them the other way."
  (edge *block* matched)
  (edge *block* otherwise))

;;; ------------------------------------------------------------------
;;; Patterns

(defun enum-with-choice-p (ty)
  "Is TY an enum of more than one variant? To match a value of one against a
variant is to read which it is."
  (let ((ty (prune ty)))
    (or (and (member (type-head ty) '(:option :result)) t)
        (let ((adt (adt-of ty)))
          (and adt (eq (adt-kind adt) :enum) (cdr (adt-variants adt)) t)))))

(defun bind-pattern (pat place &key site in-let test lent)
  "PAT is matched against what is at PLACE. What PAT binds by value is moved
out of there, and its variables are variables from here on. SITE is the
expression that is matched, if it is written somewhere; IN-LET, that this is
a `let` with no `else`. LENT: nothing is moved yet, and what PAT would take
is borrowed (see BIND-GUARDED). rustc points at SITE where which variant a value is
is read; at TEST, or else PAT, where a value is compared with a number or a
string; and at a variable of the pattern where that is given its value --
but for `let x = a;`, which is `a` being used, where `a` is written."
  (let ((test (or test pat)))
    (labels
        ((bind (pat place top)
           (flet ((part (sub inner &rest legs)
                    (bind sub (apply #'extend inner legs) nil))
                  (compared ()
                    (use-of place :use test))
                  (variant-read (inner from)
                    (when (enum-with-choice-p from)
                      (use-of inner :use (or site pat)))))
             (case (car pat)
               ((:p-wild :p-rest) nil)
               ((:p-lit :p-range) (compared))
               (:p-path
                (case (info pat :kind)
                  ((:none :variant)
                   (variant-read (through-pointers place (ty-of pat)) (peel (ty-of pat))))
                  (:const (compared))))
               (:p-bind
                (if (info pat :as-path)
                    (bind (info pat :as-path) place top)
                    (let ((mode (info pat :mode)) (sub (fifth pat)))
                      ;; `all @ Hold { deck, .. }`: the parts are looked at
                      ;; first, and then the whole of it goes
                      (when sub (bind sub place nil))
                      (use-of place
                              (cond ((or lent (not (eq mode :move))) :borrow)
                                    ((or (moved-type-p (ty-of pat))
                                         ;; a closure that owns something
                                         (and (var-p (place-root place)) (null (place-legs place))
                                              (cdr (gethash (place-root place) *closures*))))
                                     :move)
                                    (t :use))
                              (if (and top in-let site (eq mode :move) (null sub)) site pat)
                              :stays (or site pat))
                      (declare-var (info pat :var)))))
               (:p-ref
                (part (third pat) place
                      (make-leg :deref (if (second pat) :mut :shared) (ty-of pat) (ty-of (third pat)))))
               (:p-or
                ;; one of them matches: what is gone afterwards is what would
                ;; be gone after any of them
                (let ((start *gone*) (met :dead)
                      (binders (first-binders pat)))
                  (loop for alt in (second pat)
                        for first = t then nil
                        do (setf *gone* start)
                           ;; (each is a way of its own for the pattern to match)
                           (when (and *early* (not first)) (incf (cdr *early*)))
                           (bind alt place top)
                           ;; a name that this one does not bind, as it has been
                           ;; told that it must (E0408), has nothing in it this way
                           (unless (eq *gone* :dead)
                             (let ((mine (first-binders alt)))
                               (dolist (binder binders)
                                 (unless (find (info binder :var) mine
                                               :key (lambda (b) (info b :var)))
                                   (push (make-gone (list (info binder :var)) :uninit (list binder))
                                         *gone*)))))
                           (setf met (join met *gone*)))
                  (setf *gone* met)))
               (t
                ;; a pattern that takes a value apart looks through the pointers to it
                (let* ((inner (through-pointers place (ty-of pat)))
                       (from (peel (ty-of pat))))
                  (ecase (car pat)
                    (:p-tuple
                     (loop for sub in (second pat)
                           for i in (info pat :indices)
                           when i do (part sub inner (make-leg :tuple i from (ty-of sub)))))
                    (:p-tuple-struct
                     (let* ((kind (info pat :kind))
                            (fields (info pat :fields))
                            (variant (case kind
                                       (:some "Some") (:ok "Ok") (:err "Err")
                                       (:variant (variant-name (info pat :variant)))))
                            (within (if variant
                                        (extend inner (make-leg :variant variant from from))
                                        inner)))
                       (when variant (variant-read inner from))
                       (loop for sub in (third pat)
                             for i in (info pat :indices)
                             when i do (part sub within
                                             (if fields
                                                 (make-leg :field (nth i fields) from (ty-of sub))
                                                 (make-leg :payload kind from (ty-of sub)))))))
                    (:p-struct
                     (let* ((variant (info pat :variant))
                            (within (if variant
                                        (extend inner (make-leg :variant (variant-name variant) from from))
                                        inner)))
                       (when variant (variant-read inner from))
                       (loop for (nil sub) in (third pat)
                             do (part sub within (make-leg :field (info sub :field) from (ty-of sub))))))
                    (:p-slice
                     (loop for sub in (second pat)
                           for i from 0
                           do (part sub inner
                                    (make-leg :element (if (rest-pattern-p sub) :rest i)
                                              from (ty-of sub))))))))))))
      (bind pat place t))))

(defun first-binders (pat)
  "Of each variable that the pattern PAT binds, the first place where it does."
  (remove-duplicates (remove nil (pattern-binders pat) :key (lambda (binder) (info binder :var)))
                     :key (lambda (binder) (info binder :var))
                     :from-end t))

(defun ways-bind-p (pat)
  "Has the pattern PAT a `|` in it whose sides bind something? Then rustc
keeps the ways that it can match apart, each with what it binds, and what
follows the pattern is in a block of its own, where they meet. Sides that
bind nothing it takes for one way to match."
  (cond ((atom pat) nil)
        ((eq (car pat) :p-or) (and (pattern-binders pat) t))
        (t (loop for part in pat thereis (ways-bind-p part)))))

(defun bind-with-ways (pat place &rest keys)
  "BIND-PATTERN, for a pattern that may not match and is not the arm of a
`match`: rustc lays out the ways that it can match as it does the arms of
one, the last of them first."
  (setf *early* (cons (incf *stamp-count*) 0))
  (apply #'bind-pattern pat place keys)
  (block-over))

(defun bind-guarded (pat guard place held next &rest keys)
  "BIND-PATTERN, for a pattern that is followed by `if` and the condition
GUARD. As rustc has it, the condition is only lent what PAT binds: what PAT
takes is taken once the condition has held, and that is where this leaves the
code, in the block HELD. Where the condition does not hold the code goes on
in the block NEXT, with nothing taken: => the places gone there, which are
those that the condition itself made so."
  (setf *early* nil)
  (apply #'bind-pattern pat place :lent t keys)
  (multiple-value-bind (holds fails)
      (let ((*lent* (append (mapcar (lambda (binder) (info binder :var)) (pattern-binders pat))
                            *lent*)))
        (flow-condition guard held next))
    (setf *gone* holds
          *block* held)
    (apply #'bind-pattern pat place keys)
    fails))

(defun flow-scrutinee (expr)
  "Go over EXPR, which a pattern is matched against where it is. Returns the
place that is: one with no root, if EXPR is a value in no variable."
  (cond ((place-expr-p expr)
         (flow-within expr)
         (expr-place expr))
        (t (flow expr)
           (make-place nil))))

;;; ------------------------------------------------------------------
;;; Expressions

(defmacro defflow ((head &rest fields) &body body)
  "Define how the parts of the AST node (HEAD . FIELDS) are gone over. NODE
is bound in BODY."
  `(setf (get ,head 'flow)
         (lambda (node)
           (declare (ignorable node))
           (destructuring-bind ,fields (cdr node)
             (declare (ignorable ,@(remove-if (lambda (s) (member s lambda-list-keywords)) fields)))
             ,@body))))

(defun ends-block-p (node)
  "Does rustc go on in another block of the function once NODE, which is not
a place, has been worked out? It does after a call and after what may panic.
(And after what has ways of its own through it, an `if`, a `match` or a loop:
going over those sees to that. A block that is left by a `break` is one
block with what follows it, to rustc, if that is the only way on.) And it
does after a drop. What is put together out of values has each in a place of
its own first, and when it is put together those places are dropped, empty as
they are, if they are of a type that Rust has anything to drop for. (What a
closure takes goes into it straight, and so does what `..rest` leaves to a
struct.) And a variable is dropped where its block ends."
  (flet ((built-in-p (ty)
           (or (primitive-operand-p ty) (eq (prune ty) :char)))
         (dropped-p (expr)
           (rust-drops-p (ty-of expr))))
    (case (car node)
      ;; (`Some(n)` and `Shape::Circle(r)` are put together, and call nothing)
      (:call (or (not (member (info node :call) '(:some :ok :err :variant :struct)))
                 (cl:some #'dropped-p (third node))))
      ((:tuple :array) (cl:some #'dropped-p (second node)))
      (:struct-lit (loop for (nil value) in (third node) thereis (dropped-p value)))
      (:block (loop for stmt in (second node)
                      thereis (and (eq (car stmt) :let)
                                   (loop for binder in (pattern-binders (second stmt))
                                         for var = (info binder :var)
                                           thereis (and var (rust-drops-p (var-type var)))))))
      ((:method-call :macro :try :vec-repeat) t)
      ;; `a..=b` is made by a call
      (:range (and (fourth node) t))
      (:unary (and (eq (second node) :neg) (int-type-p (prune (ty-of node)))))
      ;; (`a && b` has two ways through it: see the going over of that)
      (:binary (let ((op (second node)) (ty (ty-of (third node))))
                 (cond ((not (built-in-p ty)) t)
                       ;; a sum may not fit, and a number may be divided by nought
                       ((member op '(:add :sub :mul :div :rem :shl :shr))
                        (not (float-type-p (prune ty))))
                       (t nil))))
      (:op-assign (let ((op (second node)) (ty (ty-of (third node))))
                    (cond ((not (built-in-p ty)) t)
                          ((member op '(:add :sub :mul :div :rem :shl :shr))
                           (not (float-type-p (prune ty))))
                          (t nil))))
      ;; what was there is dropped first. (Nothing was, in `_`: which has no
      ;; type, either)
      (:assign (rust-drops-p (ty-of (second node)))))))

(defun flow (node)
  "Go over the expression NODE, whose value is taken: kept, passed on, or
thrown away."
  (cond ((place-expr-p node)
         (let ((taken (taken-by-use-p node)))
           ;; (the code generator is to agree: see *TAKEN-CHECKED*, in drops.lisp)
           (when taken (setf (info node :moved-out) t))
           (use-place node (if taken :move :use))))
        (t (funcall (or (get (car node) 'flow)
                        (error "moves: no way to go over ~S" (car node)))
                    node)
           (when (ends-block-p node) (block-over))
           (when (eq (prune (ty-of node)) :never) (cut)))))

(defun flow-borrowed (node &optional (site node))
  "Go over NODE, which is borrowed where it is: by the code at SITE."
  (if (place-expr-p node)
      (use-place node :borrow site)
      (flow node)))

(defflow (:lit-int value suffix))
(defflow (:lit-float value suffix))
(defflow (:lit-bool value))
(defflow (:lit-char value))
(defflow (:lit-str value))
(defflow (:lit-bytes value))
(defflow (:path segs targs &optional type-targs)
  ;; `Clone::clone`, handed over: the closure that it stands for (PATH-AS-CLOSURE)
  (when (eq (info node :kind) :rewrite) (flow (info node :rewrite))))
(defflow (:qpath ty-syn trait-syn name &optional targs))
(defflow (:rest))

(defflow (:tuple elements) (mapc #'flow elements))
(defflow (:array elements) (mapc #'flow elements))
(defflow (:array-repeat element count) (flow element))
(defflow (:vec-repeat element count) (flow element) (flow count))
(defflow (:cast operand syn) (flow operand))
(defflow (:try operand) (flow operand))
(defflow (:ref mut operand)
  (when (and mut (place-expr-p operand)) (note-write operand))
  (flow-borrowed operand node))

(defflow (:range lo hi inclusive)
  (when lo (flow lo))
  (when hi (flow hi)))

(defflow (:struct-lit segs fields base &optional targs)
  (loop for (nil value) in fields do (flow value))
  (when base
    (cond ((place-expr-p base)
           ;; `..base` takes the fields that were not written out, and leaves the rest
           (let* ((place (flow-scrutinee base))
                  (ty (prune (ty-of base)))
                  (adt (adt-of ty)))
             (dolist (field (and adt (adt-fields adt)))
               (unless (assoc (field-name field) fields :test #'string=)
                 (use-of (extend place (make-leg :field field ty (field-type field)))
                         (if (moved-type-p (field-type field)) :move :use)
                         node :stays base :mark (site-part node field))))))
          (t (flow base)))))

(defflow (:unary op operand) (flow operand))

(defflow (:binary op lhs rhs)
  (case op
    ((:and :or)
     (flow lhs)
     (block-over)
     ;; the right side is worked out on one of two ways on
     (let ((more (new-block)) (after (new-block)))
       (edge *block* more)
       (edge *block* after)
       (flow-ways nil
                  (progn (setf *block* more)
                         (flow rhs)
                         (edge *block* after)))
       (setf *block* after)))
    ;; a comparison borrows what it compares
    ((:eq :ne :lt :gt :le :ge) (flow-borrowed lhs) (flow-borrowed rhs))
    (t (flow lhs) (flow rhs))))

(defflow (:assign lhs rhs)
  (cond ((info node :discard)
         (if (place-expr-p rhs) (flow-within rhs) (flow rhs)))
        (t (flow rhs)
           (assign-place lhs))))

(defflow (:op-assign op lhs rhs)
  (flow rhs)
  (note-write lhs)
  (cond ((or (info node :op-method) (info node :library-op) (eq (info node :op) :concat))
         ;; `add_assign(&mut self, ..)`
         (use-place lhs :borrow))
        (t
         ;; `n.0 += 1` is `n.0 = n.0 + 1`, and that is `n.0` being given a value
         (multiple-value-bind (path behind) (flow-path (expr-place lhs))
           (when (and path (not behind)) (note-move-path path)))
         (use-place lhs :use))))

(defflow (:block stmts tail)
  (mapc #'flow-statement stmts)
  (when tail (flow tail)))

(defun flow-statement (stmt)
  (ecase (car stmt)
    (:item nil)
    (:expr (flow (second stmt))
     ;; what it leaves behind is dropped where the statement ends
     (when (rust-drops-p (ty-of (second stmt))) (block-over)))
    (:let
     (destructuring-bind (pat syn init else-block) (cdr stmt)
       (declare (ignore syn))
       (cond ((null init)
              (dolist (binder (pattern-binders pat))
                (let ((var (info binder :var)))
                  (when var
                    (declare-var var)
                    (unless (eq *gone* :dead)
                      (push (make-gone (list var) :uninit (list stmt)) *gone*))))))
             (t
              (let ((place (flow-scrutinee init)))
                (when else-block
                  ;; where the pattern does not match, and from where nothing comes back
                  (let ((state *gone*) (matched (new-block)) (otherwise (new-block)))
                    (flow-matched matched otherwise)
                    (block-over)
                    (setf *block* otherwise)
                    (flow else-block)
                    (setf *gone* state
                          *block* matched)))
                (if else-block
                    (bind-with-ways pat place :site init)
                    (bind-pattern pat place :site init :in-let t))
                ;; `let f = || ..;`, `let g = f;`
                (let ((known (closure-in init)))
                  (when (and known (eq (car pat) :p-bind) (info pat :var)
                             (eq (info pat :mode) :move) (null (fifth pat)))
                    (setf (gethash (info pat :var) *closures*) known))))))))))

(defflow (:if condition then else)
  (let ((then-block (new-block)) (else-block (new-block)) (after (new-block)))
    (multiple-value-bind (held failed) (flow-condition condition then-block else-block)
      (setf *gone* held
            *block* then-block)
      (flow then)
      (edge *block* after)
      (let ((met *gone*))
        (setf *gone* failed
              *block* else-block)
        (when else (flow else))
        (edge *block* after)
        (setf *gone* (join met *gone*)
              *block* after)))))

(defflow (:if-let pat scrutinee then else)
  (let ((place (flow-scrutinee scrutinee))
        (then-block (new-block)) (else-block (new-block)) (after (new-block)))
    (flow-matched then-block else-block)
    (flow-ways (progn (setf *block* then-block)
                      (bind-with-ways pat place :site scrutinee)
                      (flow then)
                      (edge *block* after))
               (progn (setf *block* else-block)
                      (when else (flow else))
                      (edge *block* after)))
    (setf *block* after)))

(defflow (:match scrutinee arms)
  (let ((place (flow-scrutinee scrutinee))
        (start *gone*) (met :dead)
        (candidate (new-block)) (after (new-block))
        (number (incf *stamp-count*))
        (way 0))
    (edge *block* candidate)
    (loop for (pat guard body) in arms
          do (let ((arm (new-block)) (next (new-block)))
               ;; the arm; and then, as rustc has it so that no arm can lean
               ;; on what the arms before it did not match, the arm after.
               ;; (So an arm that comes after one that takes whatever comes
               ;; is gone over like any other, though it never runs.)
               (edge candidate arm)
               (edge candidate next)
               (setf *gone* start
                     *block* arm)
               ;; rustc lays out the taking of what the arms bind before it
               ;; comes to what any of them does, and the last arm first. What
               ;; an arm does goes on from there, as far as its first call:
               ;; unless the arm binds in more ways than one, and then that
               ;; is a block of its own (WAYS-BIND-P). An arm with a
               ;; condition takes what it binds when the condition has held,
               ;; later than all of this
               (cond (guard
                      ;; what the condition did where it did not hold, it did
                      ;; for every arm after this one
                      (setf start (join start (bind-guarded pat guard place (new-block) next
                                                            :site scrutinee :test node))))
                     (t
                      (setf *early* (cons number way))
                      (bind-pattern pat place :site scrutinee :test node)
                      (setf way (1+ (cdr *early*)))
                      (when (ways-bind-p pat) (block-over))))
               (flow body)
               (block-over)
               (edge *block* after)
               (setf met (join met *gone*))
               (setf candidate next)))
    (setf *gone* met
          *block* after)))

(defflow (:matches scrutinee pat guard)
  (let ((place (flow-scrutinee scrutinee)))
    (cond (guard
           (let* ((start *gone*)
                  (after (new-block))
                  (failed (bind-guarded pat guard place (new-block) after :site scrutinee :test node)))
             (edge *block* after)
             (setf *gone* (join (join start failed) *gone*)
                   *block* after)))
          (t (flow-ways nil (bind-with-ways pat place :site scrutinee :test node))))))

(defflow (:loop body label)
  (flow-loop (info node :lp)
             (lambda (exit)
               (declare (ignore exit))
               (flow body)
               :dead)))

(defflow (:while condition body label)
  (flow-loop (info node :lp)
             (lambda (exit)
               (let ((inside (new-block)))
                 (multiple-value-bind (held failed) (flow-condition condition inside exit)
                   (setf *gone* held
                         *block* inside)
                   (flow body)
                   failed)))))

(defflow (:while-let pat scrutinee body label)
  (flow-loop (info node :lp)
             (lambda (exit)
               (let ((place (flow-scrutinee scrutinee))
                     (inside (new-block)))
                 (flow-matched inside exit)
                 (prog1 *gone*
                   (setf *block* inside)
                   (bind-with-ways pat place :site scrutinee)
                   (flow body))))))

(defflow (:for pat iter body label)
  (if (eq (car iter) :range)
      (funcall (get :range 'flow) iter)
      (flow iter))
  (flow-loop (info node :lp)
             (lambda (exit)
               ;; `for` is written out as a `match` on what `next()` gives,
               ;; and its `None` arm, which leaves, is the first
               (let ((inside (new-block)))
                 (edge *block* exit)
                 (edge *block* inside)
                 (prog1 *gone*
                   (setf *block* inside)
                   (bind-pattern pat (make-place nil))
                   (flow body))))))

(defflow (:labeled-block label body)
  (let* ((exit (new-block))
         (frame (list (info node :lp) '() '() exit nil)))
    (let ((*flow-loops* (cons frame *flow-loops*)))
      (flow body))
    (edge *block* exit)
    (setf *gone* (reduce #'join (second frame) :initial-value *gone*)
          *block* exit)))

(defflow (:break label value)
  (when value (flow value))
  (leave-for node 1))

(defflow (:continue label)
  (leave-for node 2))

(defflow (:return value)
  (when value (flow value)))

;;; ------------------------------------------------------------------
;;; Calls

(defflow (:call callee args)
  (case (info node :call)
    (:rewrite (flow (info node :rewrite)))
    (t (when (eq (info node :call) :funcall)
         (cond ((and (place-expr-p callee) (used-up-by-call-p callee))
                ;; an `FnOnce`: the call takes it
                (flow-within callee)
                (use-of (expr-place callee) :move callee :mark (site-part callee :called)))
               (t (flow-borrowed callee))))
       (mapc #'flow args))))

(defparameter *fn-mut-methods*
  '((:iter "map" "filter" "filter_map" "flat_map" "inspect" "take_while" "skip_while" "map_while"
     "for_each" "try_for_each" "reduce" "all" "any" "find" "find_map" "position" "rposition"
     "max_by" "min_by" "max_by_key" "min_by_key" "partition" ("fold" 1) ("try_fold" 1) ("scan" 1))
    (:vec "retain" "retain_mut" "sort_by" "sort_by_key" "sort_unstable_by" "sort_unstable_by_key"
     "sort_by_cached_key" "dedup_by" "dedup_by_key" "binary_search_by" ("binary_search_by_key" 1)
     "partition_point" ("resize_with" 1))
    (:slice "sort_by" "sort_by_key" "sort_unstable_by" "sort_unstable_by_key" "sort_by_cached_key"
     "binary_search_by" ("binary_search_by_key" 1) "partition_point")
    (:array "map" "sort_by" "sort_by_key" "sort_unstable_by" "sort_unstable_by_key"
     "sort_by_cached_key" "binary_search_by" ("binary_search_by_key" 1) "partition_point")
    (:string "retain")
    (:std "retain"))
  "The methods of the library that are declared to take an `FnMut`, by what
they are called on: a name, or a name and which argument it is. The closure
written for one of them may be called again and again. (What an Option, a
Result or the entry of a map is given is an `FnOnce`, called once at most;
and a closure that a string is searched with is taken for a pattern, with no
word said of what kind of closure that has to be.)")

(defun wanted-as-fn-mut (recv name args)
  "The closure among ARGS, the arguments of the method NAME of the library
called on RECV, that is written for an `FnMut`; NIL if none is."
  (dolist (entry (cdr (assoc (type-head (peel (ty-of recv))) *fn-mut-methods*)))
    (when (string= name (if (consp entry) (first entry) entry))
      (let ((arg (nth (if (consp entry) (second entry) 0) args)))
        (return (and (consp arg) (eq (car arg) :closure) arg))))))

(defparameter *borrowing-methods*
  (cons "iter" *iterator-methods-by-reference*)
  "The methods that the tables of builtins.lisp hand an iterator to, as that
is how the Lisp for them is written, and that only borrow it in Rust: the
iterator is still there afterwards. They are `iter`, which takes `&self`, and
those that take `&mut self`: of which there is one list, and it is not this
one. (There were two, and `rfind` was in the other.)")

(defun flow-receiver (node recv)
  "Go over RECV, which the method call NODE is made on."
  (let ((callee (info node :callee))
        (recv-type (resolve (ty-of recv)))
        (self-type (resolve (info node :self-type))))
    (cond ((not (place-expr-p recv)) (flow recv))
          ((or (not (eq (info node :self-kind) :value))
               (and (bm-p callee) (member (third node) *borrowing-methods* :test #'string=)))
           ;; `&mut self`
           (unless (or (eq (info node :self-kind) :ref) (string= (third node) "iter"))
             (note-write recv))
           (use-place recv :borrow))
          ;; `self`, and the receiver is one: it is given to the method
          ((equal recv-type self-type) (flow recv))
          ;; `self`, and the receiver is a pointer to one: what it points at
          ;; is given. Only where that is certain: a reference to an iterator
          ;; or a reader is one itself in Rust, and so the method takes the
          ;; reference; and it is in `&Vec` that `into_iter` is looked for first
          ((or (fsig-p callee) (member (type-head self-type) '(:option :result)))
           (flow-within recv)
           (use-of (through-pointers (expr-place recv) recv-type)
                   (if (moved-type-p self-type) :move :use)
                   recv))
          (t (use-place recv :borrow)))))

(defflow (:method-call recv name targs args)
  (cond ((info node :range-contains)
         (funcall (get :range 'flow) recv)
         (mapc #'flow args))
        (t (flow-receiver node recv)
           (let ((closure (and (bm-p (info node :callee)) (wanted-as-fn-mut recv name args))))
             (when closure (setf (gethash closure *wanted-kinds*) :mut)))
           (mapc #'flow args))))

(defflow (:macro name args &optional texts)
  (flet ((formatted (node)
           ;; each argument once, in the order they are written; then the
           ;; variables that the string itself names
           (let ((seen '()))
             (flet ((borrow (expr)
                      (unless (member expr seen)
                        (push expr seen)
                        (flow-borrowed expr (if (node-loc expr) expr node)))))
               (mapc #'borrow (info node :format-args))
               (dolist (piece (info node :format))
                 (when (consp piece)
                   (destructuring-bind (expr spec) (cdr piece)
                     (dolist (key '(:width :precision))
                       (when (consp (getf spec key)) (borrow (second (getf spec key)))))
                     (borrow expr))))))))
    (string-case name
      (("println" "print" "eprintln" "eprint" "format" "panic" "unreachable" "todo" "unimplemented")
       (formatted node))
      (("write" "writeln")
       (flow-borrowed (first args))
       (formatted node))
      (("assert" "debug_assert")
       (flow (first args))
       (when (info node :message) (flow (info node :message))))
      (("assert_eq" "assert_ne" "debug_assert_eq" "debug_assert_ne")
       ;; (the two are borrowed by what the macro is written out as, and
       ;; rustc points at the macro)
       (flow-borrowed (first args) node)
       (flow-borrowed (second args) node)
       (when (info node :message) (flow (info node :message))))
      ("vec" (mapc #'flow args))
      ("dbg" (flow (or (info node :expansion) (first args))))
      ("lisp" nil)
      (t (flow (info node :expansion))))))

;;; ------------------------------------------------------------------
;;; Closures

(defun whole-of-what-drops (path)
  "PATH, a place that a closure is to take by value; or what it is a part
of, where that is of a type with a `drop` of its own. Such a value gives up
no part that would be moved out of it, and so the closure takes all of it.
(OWNED-PATH, in drops.lisp, is the same rule for the code that is written.)"
  (or (and (moved-type-p (path-type-of path))
           (find-if (lambda (whole) (drop-impl-p (path-type-of whole))) (path-prefixes path)))
      path))

(defun closure-takes (uses move)
  "What a closure takes of the functions around it, having done USES with
their places: (values moved borrowed), lists of paths. A `move` closure takes
by value all it refers to; another, what it moves out of. What is taken by
value is a variable or a part of one that the closure refers to as a whole;
never something a Box holds, which goes with the Box, nor a part of what has
a `drop` of its own."
  (let* ((paths (remove-duplicates (mapcar #'first (reverse uses)) :test #'equal :from-end t))
         (by-value (if move
                       paths
                       (remove-duplicates (loop for (path how) in (reverse uses)
                                                when (eq how :move) collect path)
                                          :test #'equal :from-end t)))
         (by-value (mapcar (lambda (path)
                             (let ((path (subseq path 0 (or (position :deref path) (length path)))))
                               (whole-of-what-drops
                                (or (find-if (lambda (other) (proper-prefix-p other path)) paths)
                                    path))))
                           by-value))
         (by-value (remove-duplicates by-value :test #'equal :from-end t))
         (by-value (remove-if (lambda (path)
                                (cl:some (lambda (other) (proper-prefix-p other path)) by-value))
                              by-value)))
    (values by-value
            (remove-if (lambda (path) (cl:some (lambda (taken) (prefix-p taken path)) by-value))
                       paths))))

(defun in-capture-order (paths)
  "PATHS, what a closure takes by value, in the order that rustc has it take
them in: the parts of one variable together, in the order that the fields
they are in are declared in, whatever order the closure names them in."
  (labels ((rank (step whole)
             (cond ((integerp step) step)
                   ((or (consp step) (eq step :deref)) 0)
                   (t (let ((adt (adt-of whole)))
                        (or (and adt (position (field-name step) (adt-fields adt)
                                               :key #'field-name :test #'string=))
                            0)))))
           (before (a b)
             (loop for i from 1 below (min (length a) (length b))
                   for ra = (rank (nth i a) (path-type-of (subseq a 0 i)))
                   for rb = (rank (nth i b) (path-type-of (subseq b 0 i)))
                   do (cond ((< ra rb) (return t))
                            ((> ra rb) (return nil)))
                   finally (return nil))))
    (loop for root in (remove-duplicates (mapcar #'car paths) :from-end t)
          append (stable-sort (remove root paths :key #'car :test-not #'eq) #'before))))

(defun path-type-of (path)
  "The type of what is at PATH."
  (let ((ty (prune (var-type (car path)))))
    (dolist (step (cdr path) ty)
      (setf ty (prune (cond ((integerp step) (nth (1+ step) ty))
                            ((eq step :deref) (second ty))
                            ((not (consp step)) (field-type step))
                            ((eq (car step) :element) (second ty))
                            ((member (third step) '(:some :ok)) (second ty))
                            ((eq (third step) :err) (third ty))
                            (t (field-type (third step)))))))))

(defflow (:closure params ret body &optional move)
  (let ((taker (make-taker (info node :depth)
                           (or (info node :kind) (gethash node *wanted-kinds*)))))
    ;; the body runs later, and maybe often: it is gone over on its own, with
    ;; the places of the functions around it as they are when it is made
    (let ((*takers* (cons taker *takers*))
          (*gone* (if (eq *gone* :dead) :dead '()))
          (*block* (new-block))
          ;; (rustc goes over the body as a function of its own)
          (*stamps* (make-hash-table :test 'equal))
          (*early* nil))
      (push *block* *roots*)
      (flow body))
    ;; making it takes what it uses
    (multiple-value-bind (moved borrowed) (closure-takes (taker-uses taker) move)
      (setf (taker-taken taker) moved
            (gethash node *closure-facts*)
            (cons (and (find :move (taker-uses taker) :key #'second) t)
                  (and (or (cl:some #'path-taken-by-use-p moved)
                           (and (not move) (find :write (taker-uses taker) :key #'second)))
                       t)))
      (dolist (path borrowed)
        ;; (a closure around this one borrows it as this one does)
        (use-path path nil :borrow node node
                  (if (find-if (lambda (use) (and (eq (second use) :write) (equal (first use) path)))
                               (taker-uses taker))
                      :write
                      :borrow)))
      (dolist (path (in-capture-order moved))
        (let ((mark (site-part node path))
              (keeper (keeper-of path)))
          (cond ((not (path-taken-by-use-p path))
                 (use-path path nil :use node mark))
                ;; inside a closure that is to keep it
                (keeper
                 (note-kept keeper path node mark)
                 (use-path path nil :use node mark :move))
                (t (use-path path nil :move node mark))))))))

;;; ------------------------------------------------------------------
;;; Entry points

(defun call-going-over (body thunk)
  "Call THUNK, which goes over BODY; and then say what it found wrong."
  (let ((*gone* '()) (*findings* '()) (*move-paths* '()) (*flow-loops* '()) (*takers* '())
        (*stamps* (make-hash-table :test 'equal)) (*stamp-count* 0) (*early* nil)
        (*site-parts* (make-hash-table :test 'eq))
        (*closure-facts* (make-hash-table :test 'eq))
        (*closures* (make-hash-table :test 'eq))
        (*wanted-kinds* (make-hash-table :test 'eq))
        (*blocks* (make-array 16 :adjustable t :fill-pointer 0))
        (*block* 0) (*roots* '())
        (*flow-body* body))
    (setf *block* (new-block))
    (push *block* *roots*)
    (funcall thunk)
    (keep-move-errors (mapcar #'finding-error (settled-findings)))))

(defun check-moves (body)
  "Go over BODY, the body of a function whose types have been worked out."
  (call-going-over body (lambda () (flow body))))

;;; The variables of the prompt stay, from one line typed there to the next:
;;; and so does what is known of them. The lines are gone over as the one
;;; function body that they add up to.

(defstruct (prompt-moves (:constructor make-prompt-moves (gone paths closures)))
  gone                                  ; as *GONE*: what the lines so far have left empty
  paths                                 ; as *MOVE-PATHS*
  closures)                             ; ((variable . facts) ...): see *CLOSURES*

(defun prompt-var-p (var)
  (eq (var-kind var) :repl))

(defun check-moves-in-statements (stmts tail)
  "Go over statements typed at the prompt, knowing what the lines before
them moved. The value of TAIL is shown: if it is a place, what is there is
looked at, and stays. Returns what the lines to come have to know, a
PROMPT-MOVES; or NIL if these never get to their end, and change nothing."
  (let ((before (crate-repl-moves *crate*))
        (after nil))
    (call-going-over (list stmts tail)
                     (lambda ()
                       (when before
                         (setf *gone* (copy-list (prompt-moves-gone before)))
                         ;; (in the order that the lines before came to them in)
                         (mapc #'note-move-path (reverse (prompt-moves-paths before)))
                         (loop for (var . facts) in (prompt-moves-closures before)
                               do (setf (gethash var *closures*) facts)))
                       (mapc #'flow-statement stmts)
                       (when tail (flow-borrowed tail))
                       (unless (eq *gone* :dead)
                         (flet ((of-the-prompt (path) (prompt-var-p (car path))))
                           (setf after
                                 (make-prompt-moves
                                  (remove-if-not #'of-the-prompt *gone* :key #'gone-path)
                                  (remove-if-not #'of-the-prompt *move-paths*)
                                  (loop for var being the hash-keys of *closures* using (hash-value facts)
                                        when (prompt-var-p var) collect (cons var facts))))))))
    after))

(defun keep-prompt-moves (crate moves)
  "The statements that MOVES came of have run: the variables of the prompt
are as it says. (What it says of a variable that has since been declared
again, and cannot be named any more, is forgotten.)"
  (when moves
    (flet ((named-p (var) (eq (gethash (var-name var) (crate-repl-vars crate)) var)))
      (setf (crate-repl-moves crate)
            (make-prompt-moves
             ;; (where it went is in a line that is not there to be shown again)
             (loop for g in (prompt-moves-gone moves)
                   when (named-p (car (gone-path g)))
                     collect (make-gone (gone-path g) (gone-kind g)
                                        (list (if (find-if #'called-mark-p (gone-sites g))
                                                  (list :earlier :called)
                                                  (list :earlier)))))
             (remove-if-not #'named-p (prompt-moves-paths moves) :key #'car)
             (remove-if-not #'named-p (prompt-moves-closures moves) :key #'car))))))

(defun prompt-var-note (crate var)
  "What to say of the prompt's variable VAR, if there is nothing in it, or
in a part of it: NIL if it is whole."
  (let* ((moves (crate-repl-moves crate))
         (gone (and moves (remove var (prompt-moves-gone moves)
                                  :key (lambda (g) (car (gone-path g))) :test-not #'eq))))
    (cond ((null gone) nil)
          ((find :uninit gone :key #'gone-kind) "no value yet")
          ((find-if (lambda (g) (null (cdr (gone-path g)))) gone) "moved")
          (t (format nil "~{`~A`~^, ~} moved"
                     (sort (mapcar (lambda (g) (path-string (gone-path g))) gone) #'string<))))))
