(in-package :clrust.compiler)

;;;; What is lent, and until when
;;;
;;; A reference is a loan of the place it was made of, and while it may still
;;; be used the place is not all its owner's: it is not written to, moved or
;;; dropped while it is lent at all, and not so much as read while it is lent
;;; to be written to. rustc works that out for each function on its own, and
;;; so does this.
;;;
;;; The body is laid out as a graph first: blocks of events, each leading to
;;; the blocks that the code can go on in. An event says that a local -- a
;;; variable, or a place that a value waits in until it is used -- is given a
;;; value or is used, or that a place is read, written to, lent or moved out
;;; of. Then two things are worked out over the graph. Going backwards, which
;;; locals are still to be used at each point: a loan is of no concern once
;;; nothing that holds it is. Going forwards, which loans each local may
;;; hold. Where a place is used in a way that a loan of it forbids, and a
;;; local that holds that loan is still to be used, that is an error.
;;;
;;; All of it errs one way. A program that rustc compiles must never be
;;; refused, and one that it refuses may be let through: so wherever what a
;;; value holds cannot be told for certain it is taken to hold nothing, and a
;;; local is taken to be used only where it certainly is.
;;;
;;; What a local holds is kept as two sets of loans. OWN: for a local that is
;;; a reference, what the reference itself was lent; for one that is an
;;; iterator, what each thing that it gives is lent. INNER: what the rest of
;;; its value holds, as one set, however many lifetimes its type has. A value
;;; that is taken out of a local whose INNER stands for more than one
;;; lifetime is taken to hold nothing, since which of the loans it took with
;;; it cannot be told.

(defstruct (loan (:constructor make-loan (index root legs mut site spot)))
  index                                 ; its number, in the order they are come to
  root                                  ; the local that is lent, or a part of which is
  legs                                  ; LEGs: the way from ROOT to what is lent
  mut                                   ; lent to be written to
  site                                  ; the expression that lends it
  spot                                  ; the place, for the words of a message
  (reserved nil)                        ; it is not lent to be written to yet, but is to be: see RESERVE
  (for-good nil))                       ; the call that keeps it for good, of a thread in the closure that it is lent to: see LENT-ON-FOR-GOOD

(defstruct (btemp (:constructor make-btemp (type &optional lost)))
  type                                  ; a place of its own for a value that waits to be used
  lost)                                 ; it is a value in no variable that is lent, and that goes: see CERTAIN-TEMPORARY-P

(defstruct (bblock (:constructor make-bblock (index)))
  index
  (events '())                          ; the latest first, until the body has been gone over
  (next '())                            ; the blocks that the code goes on in
  (live 0)                              ; the locals still to be used where the block begins
  own inner)                            ; what each local holds there; NIL if nothing is known yet

(defstruct (spot (:constructor make-spot (root legs way behind lent place type)))
  root                                  ; the local it is, or is a part of; NIL if it is in none
  legs                                  ; the way from ROOT to it, as far as a loan of it goes
  way                                   ; all of the way from ROOT to it
  behind                                ; a `&` lies on the way: lending it lends nothing new
  lent                                  ; what the references on the way to it were lent
  place                                 ; the PLACE, for the words of a message
  type
  (expr nil)                            ; the expression that it is written as, where it is written
  (capture nil))                        ; the CAPTURE that it is lent or taken for, where a closure does that

(defvar *bblocks* nil "The blocks of the body being gone over.")
(defvar *bblock* nil "The block that the code being gone over is in.")
(defvar *blocals* nil "local -> its number.")
(defvar *bloans* nil "The loans made in the body, by number.")
(defstruct (bscope (:constructor make-bscope (end &optional drops)))
  end                                   ; the node at whose end its variables go: NIL if where that is is not known
  drops                                 ; true if something with no name is dropped when it is left: what a `for` loop goes round with
  (vars '()))                           ; the variables that are its own, the latest first

(defstruct (bloop (:constructor make-bloop (lp exit head dest scopes back)))
  lp                                    ; what the checker knows the loop, or the labeled block, by
  exit                                  ; the block that the code goes on in after it
  head                                  ; the block that each turn starts in: NIL for a labeled block
  dest                                  ; where its value waits, if that holds anything
  scopes                                ; *BSCOPES* where it begins
  back                                  ; what is wanted of a value that it is left with: see *BBACK*
  (kept '()))                           ; of each such value, whether it KEEPS-REGION-P: the latest first

(defstruct (blame (:constructor make-blame (node)))
  node)                                 ; an expression that rustc says hands back what is below it: NIL if it does not, or that is not known yet

(defvar *bloops* '() "The BLOOPs of the loops and labeled blocks being gone over.")
(defvar *bscopes* '() "The BSCOPEs that the code being gone over is in, the innermost first.")
(defvar *bparams* '() "The parameters of the body being gone over that are variables.")
(defvar *btemps* nil
  "A list in a cons: the values in no variable that go when the statement
being gone over ends.")
(defvar *bbinders* nil "variable -> the pattern that declares it.")
(defvar *bkind* nil
  "What the body being gone over hands back: :SHARED or :MUT, a reference;
:PLAIN, anything else; NIL if that is not looked at, as in what a constant
is.")
(defvar *bopaque* nil
  "True in a function that says of what it hands back only that it is an
`impl Trait`, with no lifetime in it: so nothing lent in the function can be
in it.")
(defvar *bfaults* nil
  "(results . taken), while the body of a function is gone over, closures
and all: the errors found in it that are of its types and not of its borrows,
the latest first. They are of what a thread is given that Rust will not let
it have, or would hand back: see GIVEN-TO-A-THREAD. RESULTS are those of
what a thread would hand back, which rustc comes to first: where there are
any, it says nothing of the others. And it does not go over the borrows of a
function whose types are wrong: so where there is one of either kind, nothing
else is said of the function.")
(defvar *bclosure* nil
  "The closure whose body is gone over; NIL in the body of a function.")
(defvar *bclosures* nil
  "A list in a cons, while the body of a function is gone over, closures and
all: (variable . closure) for each variable that a `let` gave a closure
written there. Such a variable is the closure, wherever it is named: no other
value has its type.")
(defvar *bfound* nil
  "A list in a cons, for as long: the errors of the function's borrows, the
latest first.")
(defvar *bimpl* nil
  "True in a function that hands back something with an `impl Trait` in its
type, anywhere in it: :BOUND if that says a lifetime, as `impl Fn() + 'a`
does. See ESCAPE-ROUTE.")
(defvar *bglobal* nil "True in what a constant or a static is.")
(defvar *bbody* nil "The body being gone over.")
(defvar *bback* nil
  "What is wanted of the expression that is about to be gone over: (kind seen
. blames), or NIL if nothing is. KIND is as *BKIND* if its value is what the
body hands back, and NIL if not. SEEN is the type that its value is taken as,
where that is a reference to fewer references than it is: see LOOKED-THROUGH.
BLAMES are the expressions around it that rustc may say hand its value back,
the outermost first.")
(defvar *bthis* nil "The same, of the expression that is being gone over.")
(defvar *lifetime-memo* nil "type -> how many lifetimes it has: see LIFETIMES-IN.")
(defvar *structs-met* nil
  "A list in a cons, while the fields of a struct or an enum are looked at: the
structs and enums that they hold, each as often as it is held. See
LIFETIMES-OF-STRUCT. NIL otherwise.")

;;; ------------------------------------------------------------------
;;; What a type can hold

(defun lock-error-of-p (error held)
  "Is the type ERROR that of the error that a lock gives where it would have
given a HELD? It has a HELD in it: so in a `LockResult<G>`, which is a
`Result<G, PoisonError<G>>`, both parts are lent for one lifetime."
  (let ((error (resolve error)))
    (and (eq (type-head error) :std)
         (member (second error) '(poison-error try-lock-error))
         (equal (third error) (resolve held)))))

(defun lifetimes-in (ty)
  "How many lifetimes the type TY has: 0, 1, or 2 for two or more, and for a
type that cannot be told of. A value of a type with none holds no loan."
  (let ((ty (prune ty)))
    (flet ((sum (types)
             (let ((n 0))
               (dolist (part types (min 2 n))
                 (incf n (lifetimes-in part))))))
      (cond ((tv-p ty) 2)
            ;; (what a path's `display` gives is a view of the path)
            ((atom ty) (if (eq ty :path-display) 1 0))
            (t (case (car ty)
                 (:ref (min 2 (1+ (lifetimes-in (third ty)))))
                 ((:box :vec :option :slice :array) (lifetimes-in (second ty)))
                 (:result (if (lock-error-of-p (third ty) (second ty))
                              (lifetimes-in (second ty))
                              (sum (list (second ty) (third ty)))))
                 (:tuple (sum (cdr ty)))
                 ;; (a raw pointer has borrowed nothing)
                 (:ptr 0)
                 ;; a guard, or the entry of a map, has borrowed what it came from
                 (:std (cond ((or (member (second ty) *guard-kinds*)
                                  (map-entry-type-p ty))
                              (min 2 (1+ (sum (cddr ty)))))
                             ;; (it holds the closure that it is made by, or what
                             ;; the block took)
                             ((member (second ty) '(lazy-lock lazy-cell async-block)) 2)
                             (t (sum (cddr ty)))))
                 (:adt (cond (*structs-met* (push ty (car *structs-met*)) 0)
                             ((and *lifetime-memo* (gethash ty *lifetime-memo*)))
                             (t (lifetimes-of-struct ty))))
                 ;; a closure, an iterator, a trait object: whatever went into it
                 (t 2)))))))

(defparameter *nesting-of-a-type* 12
  "How deep the types are, one in another, that LIFETIMES-OF-STRUCT looks at: a
`Row<T>` that holds a `Row<(T, T)>` has no end of them, and what the first of
those hold is what all of them do.")

(defun nested-deeper-p (ty depth)
  "Are there more than DEPTH types in TY, each in the one before?"
  (and (consp ty)
       (or (zerop depth)
           (cl:some (lambda (part) (nested-deeper-p (prune part) (1- depth))) (cdr ty)))))

(defun structs-below (ty)
  "TY, a struct or an enum, and every one that is anywhere in it, each once: a
table of each type -> (own . held), how many lifetimes it has by itself and
which structs and enums its fields hold, one as often as it is held. OWN is 2
if nothing is known of it."
  (let ((table (make-hash-table :test 'equal)) (next (list ty)))
    (loop while next
          do (let ((ty (pop next)))
               (unless (gethash ty table)
                 (let ((adt (adt-of ty)) (*structs-met* (list '())) (own 0))
                   (if adt
                       (dolist (field (adt-field-types adt))
                         (setf own (min 2 (+ own (lifetimes-in field)))))
                       (setf own 2))
                   (let ((held (remove-if (lambda (held) (nested-deeper-p held *nesting-of-a-type*))
                                          (car *structs-met*))))
                     (setf (gethash ty table) (cons own held)
                           next (append held next)))))))
    table))

(defun one-way-p (from to table)
  "Is there one way and no other from FROM to TO, of TABLE (see STRUCTS-BELOW),
that comes by no type twice? There is at least one. It is the only one if
without any of its steps there is none."
  (labels ((way (without)
             ;; => the types on a way, the last first; not by the step WITHOUT, a cons of two
             (let ((seen (make-hash-table :test 'equal)) (next (list (list from))))
               (setf (gethash from seen) t)
               (loop while next
                     do (let ((way (pop next)))
                          (when (equal (first way) to) (return way))
                          (dolist (held (cdr (gethash (first way) table)))
                            (unless (or (gethash held seen)
                                        (and without (equal (car without) (first way)) (equal (cdr without) held)))
                              (setf (gethash held seen) t)
                              (push (cons held way) next))))))))
    (loop for (held holder) on (way nil)
          always (or (null holder)
                     (and (= 1 (count held (cdr (gethash holder table)) :test #'equal))
                          (null (way (cons holder held))))))))

(defun lifetimes-of-struct (ty)
  "The same for a struct or an enum: as many as its fields have between
them, which is no fewer than it was declared with. The kinds of a syntax tree
hold one another, and there are more ways among a dozen of them than can be
gone: so each is looked at once, and then it is asked of those with a lifetime
of their own whether more than one way leads there. What has none, nor leads to
one, is kept."
  (let* ((table (structs-below ty))
         (some '())                     ; those with a lifetime of their own
         (holders (make-hash-table :test 'equal))
         (leads (make-hash-table :test 'equal)))
    (maphash (lambda (type about)
               (when (plusp (car about)) (push type some))
               (dolist (held (cdr about)) (push type (gethash held holders))))
             table)
    (let ((next some))
      (loop while next
            do (let ((type (pop next)))
                 (unless (gethash type leads)
                   (setf (gethash type leads) t
                         next (append (gethash type holders) next))))))
    (let ((n (if (gethash ty leads)
                 (let ((n 0))
                   (dolist (type some (min n 2))
                     (incf n (if (or (equal type ty) (one-way-p ty type table)) (car (gethash type table)) 2))
                     (when (>= n 2) (return 2))))
                 0)))
      (when *lifetime-memo*
        (loop for type being the hash-keys of table
              unless (gethash type leads) do (setf (gethash type *lifetime-memo*) 0))
        (setf (gethash ty *lifetime-memo*) n))
      n)))

(defun holds-p (ty) (plusp (lifetimes-in ty)))

;;; ------------------------------------------------------------------
;;; The graph

(defun fresh-block ()
  (let ((block (make-bblock (fill-pointer *bblocks*))))
    (vector-push-extend block *bblocks*)
    block))

(defun link (from to)
  "From the end of the block FROM the code can go on in the block TO."
  (pushnew to (bblock-next from)))

(defun nowhere ()
  "The code does not go on from here: what follows is in a block that
nothing leads to."
  (setf *bblock* (fresh-block)))

(defun note (&rest event)
  (push event (bblock-events *bblock*))
  nil)

(defun local-number (local)
  (or (gethash local *blocals*)
      (setf (gethash local *blocals*) (hash-table-count *blocals*))))

(defun local-type (local)
  (if (var-p local) (var-type local) (btemp-type local)))

;;; What a value holds is written (own . inner): two lists of sources, each a
;;; LOAN, or (local . part) for what a local holds when the value is put
;;; somewhere, PART being :OWN or :INNER. NIL holds nothing.

(defun held-by (local)
  (cons (list (cons local :own)) (list (cons local :inner))))

(defun all-held (value)
  (append (car value) (cdr value)))

(defun iterator-type-p (ty)
  "Is TY an iterator, or a Box of one: `Box<dyn Iterator<Item = &str>>`?"
  (let ((ty (prune ty)))
    (loop while (eq (type-head ty) :box) do (setf ty (prune (second ty))))
    (eq (type-head ty) :iter)))

(defun fitted (value ty)
  "VALUE, as much of it as a value of the type TY can hold."
  (let ((ty (prune ty)))
    (cond ((null value) nil)
          ((ref-type-p ty)
           (let ((own (car value))
                 (inner (and (holds-p (third ty)) (cdr value))))
             (and (or own inner) (cons own inner))))
          ;; an iterator holds all of it, and what it gives holds the first part
          ((iterator-type-p ty)
           (let ((all (all-held value)))
             (and all (cons (car value) all))))
          ((holds-p ty)
           (let ((all (all-held value)))
             (and all (cons nil all))))
          (t nil))))

(defun define (local value &optional fresh)
  "LOCAL is given a value that holds VALUE. FRESH: it is a new variable, and
not one that had a value before: one of the innermost block that the code is
in, which goes when that is left."
  (let ((value (fitted value (local-type local))))
    (local-number local)
    ;; (a parameter is given no value here: it has one when the body begins,
    ;; and goes when the body has been left)
    (when (and fresh (var-p local) *bscopes*)
      (pushnew local (bscope-vars (first *bscopes*))))
    (note :def local (car value) (cdr value) fresh)))

(defun declared (var pat)
  "VAR is the variable that the pattern PAT declares."
  (when (and var *bbinders*)
    (setf (gethash var *bbinders*) pat)))

(defun leave-scope (scope way)
  "The variables of SCOPE go, the latest first. WAY is how the code leaves
it: :END, at its end; :RETURN; (:break . loop) or (:continue . loop). (rustc
lays out the going of a variable once for each of those, however many
`return`s there are: see SCOPE-ERRORS.)"
  (dolist (var (bscope-vars scope))
    ;; (dropping what is in it may fail: see UNWINDS-P)
    (when (rust-drops-p (local-type var)) (note :unwind))
    (note :gone var (bscope-end scope) way))
  (when (bscope-drops scope) (note :unwind)))

(defun leave-scopes (scopes way)
  (dolist (scope scopes)
    (leave-scope scope way)))

(defun kept (value ty)
  "A place of its own for a value of type TY that holds VALUE, until it is
used: NIL if it holds nothing, and need not be kept track of."
  (let ((value (fitted value ty)))
    (when value
      (let ((temp (make-btemp ty)))
        (local-number temp)
        (note :def temp (car value) (cdr value) t)
        temp))))

(defun used (temps site &optional how)
  (dolist (temp temps)
    (when temp (note :use temp site how))))

(defun together (temps)
  "What a value holds that is made of the values in TEMPS."
  (let ((all (loop for temp in temps
                   when temp append (all-held (held-by temp)))))
    (and all (cons nil all))))

(defun either (temps)
  "What a value holds that is one of the values in TEMPS, whichever: what
each of them holds, as that one holds it. (Put TOGETHER, what two references
hold is inside a value: and a reference to a String has nothing inside it.)"
  (let ((own '()) (inner '()))
    (dolist (temp temps)
      (when temp
        (let ((held (held-by temp)))
          (setf own (append own (car held))
                inner (append inner (cdr held))))))
    (and (or own inner) (cons own inner))))

(defun rehomed (flat from to)
  "FLAT, what a value of the type FROM holds, as what a value of the type TO
holds that was a part of it, or is made of it and nothing else: NIL unless
both have one lifetime, which is then the same one."
  (and flat
       (= 1 (lifetimes-in from))
       (= 1 (lifetimes-in to))
       (if (ref-type-p (prune to)) (cons flat nil) (cons nil flat))))

;;; ------------------------------------------------------------------
;;; Places

(defun reference-leg-p (leg)
  (and (eq (leg-kind leg) :deref) (member (leg-what leg) '(:shared :mut)) t))

(defun enclosing-type (root way)
  "The type of the value that the place at the end of WAY is a part of, and
that ROOT's INNER is the loans of."
  (let ((ty (prune (local-type root))))
    (if (and way (reference-leg-p (first way)) (ref-type-p ty))
        (third ty)
        ty)))

(defun place-holds (root way ty)
  "What the value of type TY at the end of WAY from ROOT holds, as one list."
  (cond ((null root) nil)
        ((not (holds-p ty)) nil)
        ((null way) (all-held (held-by root)))
        ((= 1 (lifetimes-in (enclosing-type root way))) (list (cons root :inner)))
        (t nil)))

(defun place-value (root way ty)
  "What a value holds that is read out of the place: of type TY, at the end
of WAY from ROOT."
  (cond ((null root) nil)
        ((null way) (held-by root))
        (t (let ((flat (place-holds root way ty)))
             (and flat (if (ref-type-p (prune ty)) (cons flat nil) (cons nil flat)))))))

(defun place-start (expr)
  "What the place expression EXPR starts from: the variable, or the
expression whose value it is a part of."
  (loop
    (let ((base (case (car expr)
                  ((:field :index) (second expr))
                  (:unary (third expr))
                  (t (return expr)))))
      (if (place-expr-p base)
          (setf expr base)
          (return base)))))

(defun index-nodes (expr)
  "The `[..]` of the place expression EXPR, the innermost first."
  (let ((found '()))
    (loop while (place-expr-p expr)
          do (case (car expr)
               (:field (setf expr (second expr)))
               (:index (push expr found) (setf expr (second expr)))
               (:unary (setf expr (third expr)))
               (t (return))))
    found))

(defun lower-index (node)
  "Go over what is written between the brackets of NODE. => where its value
waits, if that holds anything."
  (let ((index (third node)))
    (cond ((eq (car index) :range)
           (when (second index) (lower (second index)))
           (when (third index) (lower (third index)))
           nil)
          (t (lower-operand index)))))

(defun new-loan (root legs mut site spot)
  (let ((loan (make-loan (fill-pointer *bloans*) root legs mut site spot)))
    (vector-push-extend loan *bloans*)
    loan))

(defun tracked-var-p (var)
  "Is VAR a variable that loans are kept track of? One of the prompt's is
not: it stays from one line to the next, and what is known of it would have
to."
  (and (var-p var) (not (eq (var-kind var) :repl))))

(defun pointer-leg (ty)
  "The leg from a value of the type TY, a pointer, to what it points at: NIL
if TY is no pointer. TY is pruned."
  (let ((to (case (type-head ty)
              (:ref (third ty))
              (:box (second ty))
              (t (pointee ty)))))
    (and to
         (make-leg :deref (case (type-head ty)
                            (:ref (if (second ty) :mut :shared))
                            (:box :box)
                            (t (if (rc-inner ty) :rc :other)))
                   ty (prune to)))))

(defun certain-temporary-p (node)
  "Is the value of NODE, which is in no variable, certainly kept in a place
of its own that is gone when the function has been left, if not before? What
rustc can work out beforehand it keeps for good, and a reference to that can
be handed back: `&[1, 2]`, `&Some(5)`. It never does that with what a
function hands back if dropping it does anything."
  (and (not *bglobal*)
       (case (car node)
         (:method-call (not (info node :range-contains)))
         (:macro (and (member (second node) '("format" "vec") :test #'string=) t))
         (:call (and (member (info node :call) '(:fn :funcall :rewrite)) t)))
       (let ((ty (ty-of node)))
         (and ty
              (not (eq (type-head (prune ty)) :iter))
              (rust-drops-p ty)))))

(defun lost-temporary (expr goes)
  "Go over EXPR, whose value is in no variable, and is lent, or a part of it
is. => the place of its own that it is kept in for that. GOES: nothing can
keep it there past the end of the statement, as `let r = &make();` would."
  (let* ((lost (certain-temporary-p expr))
         (temp (make-btemp (ty-of expr) lost)))
    (define temp (lower expr) t)
    (when (and lost goes *btemps*)
      (push temp (car *btemps*)))
    temp))

(defun lower-place (expr mut &optional self-type receiver)
  "Go over what is worked out on the way to the place EXPR: an index, a
call that it is a part of the result of. MUT: it is to be written to, or lent
for that. Where a method answers for a step of the way -- `v[i]` is
`*Index::index(&v, i)`, and `*rc` is `*Deref::deref(&rc)` -- what has been
come to is lent to the method there, and the way goes on from the reference
that comes back. With SELF-TYPE, EXPR is what a method of that type is
called on, and the place is the value of that type which its pointers lead
to. RECEIVER: it is lent to a method there and then, and so a value in no
variable that it is, or is a part of, goes when the statement ends. => the
SPOT that the place is."
  (let* ((place (expr-place expr))
         (start (place-start expr))
         (indexes (index-nodes expr))
         (passed '())
         (type (ty-of expr))
         (root nil) (legs '()) (way '()) (behind nil) (lent '()))
    (if (place-expr-p start)
        (let ((var (info start :var)))
          (when (tracked-var-p var)
            (local-number var)
            (setf root var)))
        (setf root (lost-temporary start receiver)))
    (labels ((reference-lent ()
               ;; what the reference that is looked through here was lent
               (cond ((null root) nil)
                     ((null way) (list (cons root :own)))
                     ((= 1 (lifetimes-in (enclosing-type root way))) (list (cons root :inner)))
                     (t nil)))
             (so-far (leg)
               (make-spot root (reverse legs) (reverse way) behind lent
                          (make-place (place-root place) (reverse passed))
                          (leg-from leg)))
             (through (leg kind)
               ;; the way goes on behind a reference: LEG is where it is looked through
               (ecase kind
                 (:shared (setf lent (reference-lent)
                                behind t))
                 (:mut (setf lent (append lent (reference-lent)))
                       (unless behind (push leg legs))))
               (push leg way))
             (called (leg node)
               ;; a method is lent what has been come to, and gives a reference back
               (let* ((mut (and mut (not behind) (not (eq (leg-what leg) :rc))))
                      (site (or node expr))
                      (spot (so-far leg))
                      (from (prune (leg-from leg)))
                      (to (prune (leg-to leg))))
                 ;; (what is indexed, where it is an index)
                 (setf (spot-expr spot) (if node (second node) expr))
                 (when root (note :use root site))
                 (let* ((handed (kept (lend-spot spot mut site) (list :ref mut from)))
                        (index (and node (lower-index node))))
                   (used (list handed index) site)
                   (note :unwind)       ; (a call: see UNWINDS-P)
                   (let ((back (make-btemp (list :ref mut to))))
                     ;; (what it refers to holds what was in the value that
                     ;; was lent: a reference, if it is one, holds that itself)
                     (define back (and handed
                                       (cons (list (cons handed :own))
                                             (all-held (rehomed (list (cons handed :inner)) from to))))
                             t)
                     (setf root back legs '() way '() behind nil lent '())
                     (through (make-leg :deref (if mut :mut :shared) (list :ref mut to) to)
                              (if mut :mut :shared))))))
             (go-by (leg)
               (ecase (leg-kind leg)
                 ((:field :tuple :payload :element :variant)
                  (unless behind (push leg legs))
                  (push leg way))
                 (:index
                  (let ((node (pop indexes)))
                    (cond ((leg-what leg)
                           ;; the language's own: the index is worked out, and that is all
                           (used (list (and node (lower-index node))) node)
                           (note :unwind) ; (it is checked against the length: see UNWINDS-P)
                           (unless behind (push leg legs))
                           (push leg way))
                          (t (called leg node)))))
                 (:deref
                  (case (leg-what leg)
                    ((:shared :mut) (through leg (leg-what leg)))
                    ;; (what a raw pointer is to is nobody's that is known of:
                    ;; the pointer is read, and from there on there is nothing
                    ;; to keep track of)
                    (:raw
                     (when root
                       (note :use root expr)
                       (note :access root (reverse legs) :read expr (so-far leg)))
                     (setf root nil legs '() way '() behind nil lent '()))
                    (:box (unless behind (push leg legs))
                     (push leg way))
                    (t (called leg nil)))))
               (push leg passed)))
      (mapc #'go-by (place-legs place))
      (when self-type
        ;; the pointers that the method is found behind
        (loop
          (let* ((ty (prune type))
                 (leg (and (not (equal (resolve ty) self-type)) (pointer-leg ty))))
            (unless leg (return))
            (go-by leg)
            (setf type (leg-to leg))))))
    (let ((spot (make-spot root (reverse legs) (reverse way) behind lent
                           (make-place (place-root place) (reverse passed))
                           type)))
      (setf (spot-expr spot) expr)
      spot)))

(defun lend-spot (spot mut site &key (at site) (kind (if mut :mut :shared)))
  "The place SPOT is lent by the code at SITE, to be written to if MUT: =>
what the reference holds. AT: the code that it is lent by, if that is not
SITE but the call that SITE waited for; KIND is then :ACTIVATE. See RESERVE."
  (let* ((root (spot-root spot))
         (loan (and root (not (spot-behind spot))
                    (new-loan root (spot-legs spot) mut site spot))))
    (when root
      (note :access root (spot-legs spot) kind at spot))
    (cons (append (and loan (list loan)) (spot-lent spot))
          (place-holds root (spot-way spot) (spot-type spot)))))

(defvar *lent-spot* nil
  "The place that LOWER-BORROW lent the last time: for LOWER-ARGUMENTS, which
asks what a `&mut place` that a function is handed is a reference to.")

(defun lower-borrow (expr mut site)
  "The place EXPR is lent where it is, by the code at SITE."
  (let ((spot (lower-place expr mut)))
    (when (spot-root spot) (note :use (spot-root spot) site))
    (setf *lent-spot* spot)
    (lend-spot spot mut site)))

(defun mut-ref-p (ty)
  (let ((ty (prune ty)))
    (and (ref-type-p ty) (second ty) t)))

(defun lower-read (expr)
  "The value of the place EXPR is taken: copied out of it, or moved. A `&mut`
is moved like any other value that is not Copy: `let all = (lines, 1);` gives
it away. (Where a reference is asked for by name it is not taken at all: what
it refers to is lent anew, and the checker of types has said so. See LOWER.)"
  (let* ((spot (lower-place expr nil))
         (root (spot-root spot))
         (ty (ty-of expr)))
    (when root
      (note :use root expr)
      (cond ((copy-type-p ty) (note :access root (spot-legs spot) :read expr spot))
            ((or (moved-type-p ty) (mut-ref-p ty))
             (note :access root (spot-legs spot) :move expr spot))))
    (place-value root (spot-way spot) ty)))

(defun pointed-spot (expr mut)
  "The place that the value of the place EXPR, a `&mut`, refers to."
  (lower-place expr mut (resolve (third (prune (ty-of expr))))))

(defun lower-reborrow (expr mut)
  "The place EXPR holds a `&mut`, and is written where a reference is asked
for by name: `let again: &mut Vec<u32> = lines;`. Rust does not give it away
there, as it would a String. It lends what it refers to anew, as `&mut
*lines` would: or as `&*lines` would, unless MUT."
  (let ((spot (pointed-spot expr mut)))
    (when (spot-root spot) (note :use (spot-root spot) expr))
    (lend-spot spot mut expr)))

(defun lower-assign (lhs temp node)
  "What waits in TEMP is put in the place LHS, by NODE. (It waits until it
is there: what it holds is lent still when the place is written to.)"
  (let* ((spot (lower-place lhs t))
         (root (spot-root spot)))
    ;; (what was there is dropped first, and that may fail: see UNWINDS-P)
    (when (and (ty-of lhs) (rust-drops-p (ty-of lhs))) (note :unwind))
    (cond ((null root) (used (list temp) node))
          ((and (null (spot-way spot)) (var-p root))
           (note :access root nil :write node spot)
           (used (list temp) node)
           (define root (and temp (held-by temp))))
          (t
           (note :use root lhs)
           (note :access root (spot-legs spot) :write node spot)
           (used (list temp) node)
           ;; what was lent of the place is lent of what it was, and that is
           ;; no more: see WRITTEN-OVER
           (unless (spot-behind spot)
             (note :over root (spot-legs spot)))
           ;; what is put in a part of a variable, the variable holds from
           ;; then on. (What is put behind a reference is held by what the
           ;; reference was lent, and that is not kept track of.)
           (when (and temp (notany #'reference-leg-p (spot-way spot)))
             (note :add root (all-held (held-by temp))))))))

(defun reserve (spot site)
  "The place SPOT is to be lent to be written to, by the code at SITE, but
not until the rest of what a call is made with has been worked out:
`v.push(v.len())`. Until then it can be read, and lent to be read: it cannot
be written to, or lent for that, and it cannot be already. => where the
promise waits, for ACTIVATE."
  (let ((root (spot-root spot)))
    (when root
      (note :use root site)
      (note :access root (spot-legs spot) :reserve site spot)
      (unless (spot-behind spot)
        (let ((loan (new-loan root (spot-legs spot) t site spot)))
          (setf (loan-reserved loan) t)
          (kept (cons (list loan) nil) (list :ref t (spot-type spot))))))))

(defun activate (spot held site at)
  "The place SPOT, which the code at SITE said was to be lent to be written
to (see RESERVE, which gave HELD), is lent now that the call AT is come to.
=> where the reference waits."
  (when (spot-root spot) (note :use (spot-root spot) at))
  (when held (note :use held at :call))
  (kept (lend-spot spot t site :at at :kind :activate) (list :ref t (spot-type spot))))

(defun lower-arguments (args)
  "Go over ARGS, which a call is made with, in the order written. => what
waits for the call, for ARGUMENTS-READY. A `&mut` in a place that is passed
where a `&mut` is asked for is lent anew (see LOWER-REBORROW): and, like what
a method is called on, not until the others have been worked out."
  (loop for arg in args
        collect (cond ((and (eq (info arg :reborrow) :mut) (place-expr-p arg) (mut-ref-p (ty-of arg)))
                       (let ((spot (pointed-spot arg t)))
                         (list spot (reserve spot arg) arg)))
                      ((and (eq (car arg) :ref) (second arg) (place-expr-p (third arg)))
                       ;; `&mut place`: lent there and then, and what is lent
                       ;; is kept note of
                       (let ((temp (lower-operand arg)))
                         (list *lent-spot* nil nil temp)))
                      ;; (a `&mut` in a place that is passed where a `T` is
                      ;; asked for is given away, as any value is)
                      (t (lower-operand arg)))))

(defun arguments-ready (waiting site)
  "The call SITE is come to, and WAITING is what waits for it (see
LOWER-ARGUMENTS). => (values temps spots): where the values that it is made
with wait; and of each that is a `&mut` to a place, the place."
  (loop for item in waiting
        if (consp item)
          collect (destructuring-bind (spot held arg &optional temp) item
                    (if arg (activate spot held arg site) temp))
            into temps
          and collect (first item) into spots
        else
          collect item into temps
          and collect nil into spots
        finally (return (values temps spots))))

;;; What a function hands back can hold what it was lent, and its signature
;;; says which of it, the program's own or the library's: see FLOW, where that
;;; is worked out of the syntax.

(defun flow-wanted (flow names)
  "NAMES, and the lifetimes that are declared to outlive one of them: what
is lent for one of those can be handed on as lent for that. (What is lent
for good is lent by nothing that is kept track of.)"
  (let ((all (remove "'static" names :test #'equal)))
    (loop
      (let ((more (loop for (longer . shorter) in (flow-outlives flow)
                        when (and (member shorter all :test #'equal)
                                  (not (member longer all :test #'equal))
                                  (not (equal longer "'static")))
                          collect longer)))
        (if more
            (setf all (append all (remove-duplicates more :test #'equal)))
            (return all))))))

(defun flow-standing (node)
  "What each type parameter of the function that NODE calls stands for at
this call, where the function is generic: ((name . type) ...)."
  (let* ((sig (or (info node :fsig) (info node :callee)))
         (use (and (fsig-p sig) (fsig-use sig))))
    (and use (use-bindings use))))

(defun holding-names (names standing)
  "NAMES, of what a value can hold that was lent, without the type
parameters that stand at this call for a type that holds nothing: a
`Result<u8, &str>` holds under `E` all that it holds. STANDING is as
FLOW-STANDING gives it. (A type that is not known yet may hold anything.)"
  (if standing
      (remove-if (lambda (name)
                   (let ((binding (assoc name standing :test #'equal)))
                     (and binding (not (holds-p (resolve (cdr binding)))))))
                 names)
      names))

(defun with-lock-errors (wanted standing)
  "WANTED, names of what may be lent, and the type parameters that stand at
this call for the same loans as one of them does: what a `LockResult` holds
under `E` it holds under `T`. STANDING is as FLOW-STANDING gives it."
  (let ((more '()))
    (loop for (one . error) in standing
          do (loop for (other . held) in standing
                   when (lock-error-of-p error held)
                     do (when (member one wanted :test #'equal) (push other more))
                        (when (member other wanted :test #'equal) (push one more))))
    (append more wanted)))

(defun items-held (temp spot)
  "What each of the things holds that are given by what a function of the
library's is handed to go through: it waits in TEMP, or is lent from the
place SPOT, or from where it waits itself, SPOT being that. An iterator, or a Box of one, holds that apart from the rest of
what it holds (see FITTED); a reference into a collection gives references
into what was lent; and what a collection held, it gives. NIL where it is not
known: of an iterator that is a part of something, or behind a reference."
  (let* ((temp (if (btemp-p spot) spot temp))
         (spot (and (spot-p spot) spot))
         (ty (and temp (prune (btemp-type temp)))))
    (cond ((and spot (spot-root spot) (iterator-type-p (local-type (spot-root spot))))
           (and (loop for leg in (spot-way spot)
                        always (and (deref-leg-p leg) (eq (leg-what leg) :box)))
                (list (cons (spot-root spot) :own))))
          ((null temp) nil)
          ((or (iterator-type-p ty)
               (and (ref-type-p ty) (collection-type-p (third ty))))
           (list (cons temp :own)))
          ((collection-type-p ty) (all-held (held-by temp))))))

(defun flow-gathered (flow temps node spots)
  "What a call of a function of the library's holds that makes a collection
of what is gone through, `fn collect<B: FromIterator<Self::Item>>(self) -> B`:
each thing that is in the collection is one of those, so that where both have
one lifetime it is the same one. NIL where it is not certain."
  (let ((made (prune (ty-of node))))
    ;; (`(B, B)` is two of them)
    (when (and (eq (type-head made) :tuple) (equal (resolve (second made)) (resolve (third made))))
      (setf made (prune (second made))))
    (loop for (nil . items) in (flow-gathered-names flow)
          for source = (and (collection-type-p made)
                            (flow-sources flow temps (list items) nil spots))
          when source
            return (let* ((self (prune (fsig-self-type (or (info node :fsig) (info node :callee)))))
                          (item (and (eq (type-head self) :iter) (second self))))
                     (and item (cdr (rehomed source item made)))))))

(defun flow-sources (flow temps wanted &optional standing spots)
  "What the arguments, which wait in TEMPS, hold that the signature says is
lent under one of the names WANTED. A reference holds what it was lent itself
under the name of its lifetime, and the rest under the names in what it
refers to: and of the rest nothing is said unless all its names that can
hold anything at this call are wanted, since which part is under which is
not kept. STANDING is what the type parameters stand for at this call. What a
function of the library's goes through has a name for what it gives, which is
told apart: see ITEMS-HELD, and SPOTS are the places that it is lent from."
  (loop with wanted = (with-lock-errors wanted standing)
        for (top all nil items) in (flow-params flow)
        for temp in temps
        for spot = (pop spots)
        when (and items (member items wanted :test #'equal)
                  (not (and all (subsetp all wanted :test #'equal))))
          append (items-held temp spot)
        when temp
          append (let ((rest (holding-names all standing)))
                   (append (and top (member top wanted :test #'equal)
                                (list (cons temp :own)))
                           (and rest (subsetp rest wanted :test #'equal)
                                (if top
                                    (list (cons temp :inner))
                                    (all-held (held-by temp))))))))

(defun flow-result (flow temps node &optional spots)
  "What the value holds that the call NODE hands back, FLOW being what the
signature of what is called says, and TEMPS where what it was handed waits.
SPOTS are the places that references among those were lent from."
  (let ((ret (flow-ret flow)))
    (when ret
      (destructuring-bind (reference-p top rest items) ret
        (let* ((standing (flow-standing node))
               (own (and reference-p
                         ;; (what a reference refers to outlives it: so it keeps
                         ;; lent all that is lent under any of its names)
                         (flow-sources flow temps
                                       (flow-wanted flow (if top (cons top rest) rest))
                                       standing spots)))
               (inner (and rest (append (flow-sources flow temps (flow-wanted flow rest)
                                                      standing spots)
                                        (flow-gathered flow temps node spots)))))
          (cond (reference-p (and (or own inner) (cons own inner)))
                ((null inner) nil)
                ((ref-type-p (prune (ty-of node))) (cons inner nil))
                ;; an iterator holds all of it, and what it gives what the
                ;; signature says that is (as LOWER-RECEIVER and the rest have it)
                ((and items (iterator-type-p (prune (ty-of node))))
                 (cons (flow-sources flow temps (flow-wanted flow items) standing spots)
                       inner))
                (t (cons nil inner))))))))

(defun copies-put-in-p (node standing)
  "Does the call NODE put copies in a collection of what it is given
references to: `names.extend(&more)`, of two of `Vec<&str>`? STANDING is as
FLOW-STANDING gives it."
  (let* ((sig (or (info node :fsig) (info node :callee)))
         (into (cdr (assoc "Self" standing :test #'equal)))
         (item (cdr (assoc "A" standing :test #'equal)))
         (kept (and into (item-kept into))))
    (and item kept
         (fsig-p sig)
         (equal (fsig-name sig) "std::iter::Extend::extend")
         (not (equal (resolve kept) (resolve item))))))

(defun copied-sources (sources)
  "SOURCES, of what is lent, for a call that takes copies of what the
references in it are to: of a reference to a collection, what the collection
holds; and nothing is said of an iterator, where the two are not told apart."
  (loop for (temp . part) in sources
        when (and (eq part :own) (btemp-p temp) (ref-type-p (prune (btemp-type temp))))
          collect (cons temp :inner)))

(defun flow-stores (flow temps spots node)
  "Where the signature has a name in what a `&mut` refers to, as `'a` is in
`board: &mut Vec<&'a str>`, the function can put there what its arguments
hold under that name: and to rustc it has. That is so of the `&mut` itself
too, where its own lifetime is that name: what `board: &'a mut Vec<&'a str>`
is a reference to is lent, from then on, for as long as it is there at all.
SPOTS: of each argument, the place that it is a `&mut` to, if it is known to
be one. NODE is the call.

A Cell can be put something in with no more than a `&` to it, `cell.set(&text)`,
and what a method is called on with one is in SPOTS as well: see *CELLS*."
  (loop with standing = (flow-standing node)
        for (nil rest mut) in (flow-params flow)
        for spot in spots
        do (when (and rest spot (spot-root spot)
                      (or mut (let ((ty (prune (spot-type spot))))
                                (and (eq (type-head ty) :std) (member (second ty) *cells*))))
                      (holds-p (spot-type spot))
                      (notany #'reference-leg-p (spot-way spot)))
             (let ((sources (flow-sources flow temps (flow-wanted flow rest) standing)))
               (when (copies-put-in-p node standing)
                 (setf sources (copied-sources sources)))
               (when sources
                 (note :add (spot-root spot) sources))))))

(defun call-flow (node)
  "What the signature says of lifetimes, of the function that NODE calls: NIL
where nothing is known. (Of a conversion that is known when the types are.)"
  (let* ((sig (or (info node :fsig) (info node :callee)))
         (flow (and sig (fsig-flow sig))))
    (if (functionp flow) (funcall flow) flow)))

(defun lower-call-parts (args site &optional how)
  "As LOWER-PARTS, of what a call is made with."
  (let ((temps (arguments-ready (lower-arguments args) site)))
    (used temps site how)
    (together temps)))

(defun lower-own-call (args node flow)
  "NODE calls a function with ARGS, and FLOW is what its signature says, if
anything is known of that. => what the value that comes back holds."
  (multiple-value-bind (temps spots) (arguments-ready (lower-arguments args) node)
    (used temps node :call)
    (given-to-a-thread node args temps)
    (when flow
      (flow-stores flow temps spots node)
      (flow-result flow temps node spots))))

;;; ------------------------------------------------------------------
;;; Expressions

(defmacro deflower ((head &rest fields) &body body)
  "Define how the AST node (HEAD . FIELDS) is laid out. NODE is bound in
BODY, which returns what the node's value holds."
  `(setf (get ,head 'lower)
         (lambda (node)
           (declare (ignorable node))
           (destructuring-bind ,fields (cdr node)
             (declare (ignorable ,@(remove-if (lambda (s) (member s lambda-list-keywords)) fields)))
             ,@body))))

(defun looked-through (value from to)
  "VALUE, which a value of the type FROM holds, as what is held by what is
taken of it where a value of the type TO is wanted, and FROM is a reference
to more references than TO is: a `&&T` does where a `&T` is wanted, and so
does a `&mut &T`. What is taken there is the reference that the outer one
refers to, and that was not lent what the outer one was: it holds what the
outer one says is held by what it refers to, and no more. (Which of that the
inner one was lent itself, and which is held by what it refers to in its
turn, is not kept apart: nothing is said to be held by what it refers to. And
of what is taken through two references or more, nothing is said at all.)"
  (let* ((from (prune from))
         (to (prune to))
         (layers (if (and (ref-type-p from) (ref-type-p to))
                     (- (ref-depth from) (ref-depth to))
                     0)))
    (cond ((or (null value) (<= layers 0)) value)
          ((= layers 1) (and (cdr value) (cons (cdr value) nil)))
          (t nil))))

(defun through-steps (value steps to)
  "VALUE, which a reference holds, as what is held by the reference that
STEPS make of it, which is one of the type TO: see NOTE-STEPS."
  (when (eq (first (first steps)) :through)
    ;; (what the inner reference was lent is held for as long as the outer one's)
    (when value
      (setf value (cons (union (car value) (all-held value) :test #'equal) (cdr value))))
    (pop steps))
  (let ((from (loop for step in steps
                    when (eq (first step) :own-deref) return (third step))))
    (cond ((null from) value)
          (t (note :unwind)             ; (each is a call: see UNWINDS-P)
             (and value
                  (cons (car value)
                        (all-held (rehomed (cdr value)
                                           (third (prune from)) (third (prune to))))))))))

(defparameter *macros-that-call*
  '("println" "print" "eprintln" "eprint" "format" "format_args"
    "panic" "unreachable" "todo" "unimplemented"
    "write" "writeln" "assert" "debug_assert" "assert_eq" "assert_ne" "debug_assert_eq"
    "debug_assert_ne" "vec" "dbg")
  "The macros that are written out as code with a call in it.")

(defun checked-p (op operand)
  "Can the operator OP fail, with an operand like OPERAND? A sum of whole
numbers can, since it is checked for overflow, and so can whatever is done by
a method: the `+` of a String, the `==` of two of them."
  (let ((ty (and (ty-of operand) (prune (ty-of operand)))))
    (cond ((or (null ty) (tv-p ty) (member op '(:and :or :deref))) nil)
          ((int-type-p ty) (and (member op '(:add :sub :mul :div :rem :shl :shr :neg)) t))
          ((or (float-type-p ty) (member ty '(:bool :char))) nil)
          (t t))))

(defun unwinds-p (node)
  "Can what NODE does, once what it is made of has been worked out, fail,
so that the function is left by unwinding? A call can, and a sum that is
checked. That matters to what rustc says, though not to whether it says
anything: a loan that is handed back is lent still while the stack unwinds,
and rustc says of each such loan that what was lent does not live for long
enough, where of the others it says so once for each variable (see
SCOPE-ERRORS). The same is noted, as (:unwind), where a loop turns, where an
index is checked, and where a value that has something to free is dropped."
  (case (car node)
    (:call (and (member (info node :call) '(:fn :funcall)) t))
    (:method-call t)
    (:macro (and (member (second node) *macros-that-call* :test #'string=) t))
    (:try t)
    ((:binary :unary :op-assign) (checked-p (second node) (third node)))))

(defun lower (node)
  "Go over the expression NODE, whose value is taken. => what the value
holds. If its value is what the body hands back (see *BBACK*), and it is not
made of the values of other expressions that this is said of in its stead,
that is noted: (:return temp node blames)."
  (let* ((given *bback*)
         (seen (or (info node :seen-as) (second given)))
         (back (and (or given seen) (list* (first given) seen (cddr given))))
         (*bthis* back)
         (*bback* nil)
         (value (cond ((not (place-expr-p node))
                       (funcall (or (get (car node) 'lower)
                                    (error "borrows: no way to go over ~S" (car node)))
                                node))
                      ((and (info node :reborrow) (mut-ref-p (ty-of node)))
                       (lower-reborrow node (eq (info node :reborrow) :mut)))
                      (t (lower-read node))))
         (ty (ty-of node))
         ;; its value is that of expressions in it, of which the same is wanted
         (passes-on (member (car node) '(:block :if :if-let :match :loop :labeled-block))))
    (when (and (not (place-expr-p node)) (unwinds-p node))
      (note :unwind))
    (when (and seen ty (not passes-on))
      (setf value (looked-through value ty seen)))
    ;; (what a Deref of the program's gives is lent for as long as what it was
    ;; lent is, and holds what is in that)
    (let ((coerce (info node :coerce)))
      (when (and (consp coerce) (eq (first coerce) :steps))
        (setf value (through-steps value (cddr coerce) (second coerce))
              ty (second coerce)))
      ;; (a raw pointer is lent nothing: whoever has one sees to that)
      (when (and (consp coerce) (eq (first coerce) :pointer))
        (setf value nil
              ty (third coerce))))
    (cond ((null ty) nil)
          ((eq (prune ty) :never) (nowhere) nil)
          ((and (first back) (not passes-on))
           (let ((temp (kept value ty)))
             (when temp
               (note :return temp node (cddr back))
               (held-by temp))))
          (t (fitted value ty)))))

(defun lower-with (back node)
  "Go over NODE, of which BACK is wanted: see *BBACK*."
  (let ((*bback* back))
    (lower node)))

(defun handed-back (expr)
  "What is wanted of EXPR, whose value the body being gone over hands back."
  (case *bkind*
    ((nil) nil)
    ;; a reference to write through is lent anew at each place that it is
    ;; handed on from, and rustc says that the last of those hands it back:
    ;; all of EXPR, or the last expression of the block that EXPR is
    (:mut (list :mut nil (make-blame (or (case (car expr)
                                           (:block (third expr))
                                           (:labeled-block (third (third expr))))
                                         expr))))
    (t (list *bkind* nil))))

(defun keeps-region-p (node)
  "NODE is one of several expressions whose values come together, as the
arms of a `match` do, where a reference with a lifetime that is known is
wanted. Is the type of NODE just that, lifetime and all? If each of them
after the first is, rustc says of each that it hands back what it is. If one
is not, the type that they have together is of a lifetime made up for them,
and rustc says that the whole `match` hands back what they are, since the
whole is lent anew to be handed back.

A block is: what it ends with is made to be so inside it. So is an `if`, and
a `match` whose arms are. So is a parameter, of which this takes it that its
lifetime is the one wanted, and so is a string that is written out, whose
lifetime is `'static`. Whatever else it is, `&x`, a variable, a call, has a
lifetime of its own."
  (case (car node)
    ((:block :if :if-let :loop :labeled-block :lit-str :lit-bytes) t)
    (:match (not (arms-diverge-p (mapcar #'third (third node)))))
    (:path (let ((var (info node :var)))
             (and var (member var *bparams*) (ref-type-p (prune (var-type var))) t)))
    (t (let ((ty (ty-of node)))
         (and ty (eq (prune ty) :never))))))

(defun arms-diverge-p (bodies)
  "See KEEPS-REGION-P: BODIES are the expressions whose values come together,
in the order they are written."
  (loop for body in (rest bodies)
          thereis (not (keeps-region-p body))))

(defun back-for-arms (back node bodies)
  "What is wanted of each of BODIES, whose values come together as the value
of NODE, of which BACK is wanted."
  (if (and back (eq (car back) :shared) (arms-diverge-p bodies))
      (append back (list (make-blame node)))
      back))

(defun lower-operand (node)
  "Go over NODE, whose value then waits for what it is an operand of. =>
where it waits, if it holds anything."
  (kept (lower node) (ty-of node)))

(defun lower-parts (parts site &optional how)
  "Go over PARTS, in the order written, and then what SITE makes of them
all. => what a value made of them holds."
  (let ((temps (mapcar #'lower-operand parts)))
    (used temps site how)
    (together temps)))

(deflower (:lit-int value suffix) nil)
(deflower (:lit-float value suffix) nil)
(deflower (:lit-bool value) nil)
(deflower (:lit-char value) nil)
(deflower (:lit-str value) nil)
(deflower (:lit-bytes value) nil)
(deflower (:path segs targs &optional type-targs)
  ;; `Clone::clone`, handed over: the closure that it stands for (PATH-AS-CLOSURE)
  (and (eq (info node :kind) :rewrite) (lower (info node :rewrite))))
(deflower (:qpath ty-syn trait-syn name &optional targs) nil)
(deflower (:rest) nil)

(deflower (:tuple elements) (lower-parts elements node))
(deflower (:array elements) (lower-parts elements node))
(deflower (:array-repeat element count) (lower-parts (list element) node))
(deflower (:vec-repeat element count)
  (prog1 (lower-parts (list element) node)
    (lower count)))
(deflower (:cast operand syn) (lower operand))
(deflower (:pinned operand) (lower operand))

(deflower (:async closure whole) (lower closure))

(deflower (:awaited poll)
  ;; (what a future holds and what it gives may have been lent by different
  ;; things, and its type does not say: of what it gives nothing is said)
  (lower poll)
  '())

(deflower (:context) '())

(deflower (:try operand)
  ;; (where it is an `Err` or a `None` the function is left, and nothing of
  ;; that is looked at here)
  (let ((value (lower operand)))
    (rehomed (all-held value) (ty-of operand) (ty-of node))))

(deflower (:ref mut operand &optional raw)
  (cond ((place-expr-p operand) (lower-borrow operand mut node))
        ((certain-temporary-p operand)
         ;; a value in no variable that has a place of its own, which is lent.
         ;; (It may be kept there for as long as the reference is, as by `let
         ;; r = &make();`: so that it goes when the statement ends is not said.)
         (let ((root (lost-temporary operand nil)))
           (lend-spot (make-spot root '() '() nil '() nil (ty-of operand)) mut node)))
        (t
         ;; a value in no variable: it is kept somewhere, and that is lent
         (let ((value (lower operand)))
           (and value (cons nil (all-held value)))))))

(deflower (:range lo hi inclusive)
  (cond ((info node :adt)               ; a value of its own, that holds its ends
         (lower-parts (remove nil (list lo hi)) node))
        (t (when lo (lower lo))
           (when hi (lower hi))
           nil)))

(deflower (:struct-lit segs fields base &optional targs)
  (let ((temps (loop for (nil value) in fields collect (lower-operand value))))
    (when base
      (cond ((place-expr-p base)
             ;; `..base` takes the fields that were not written out
             (let ((spot (lower-place base nil)))
               (when (spot-root spot)
                 (note :use (spot-root spot) base)
                 (push (kept (place-value (spot-root spot) (spot-way spot) (ty-of base)) (ty-of base))
                       temps))))
            (t (push (lower-operand base) temps))))
    (used temps node)
    (together temps)))

(deflower (:unary op operand)
  (lower operand)
  nil)

(defun lower-compared (expr site)
  "EXPR is one side of a comparison. What is not a number or the like is
compared by a method, which is lent it."
  (cond ((not (place-expr-p expr)) (lower expr) nil)
        ((primitive-operand-p (ty-of expr)) (lower expr) nil)
        (t (kept (lower-borrow expr nil site) (list :ref nil (ty-of expr))))))

(deflower (:binary op lhs rhs)
  (case op
    ((:and :or)
     (lower lhs)
     ;; the right side is worked out on one of two ways on
     (let ((more (fresh-block)) (after (fresh-block)))
       ;; (the two ways on, in the order rustc has them in: see BLOCK-PLACES)
       (cond ((eq op :and) (link *bblock* after) (link *bblock* more))
             (t (link *bblock* more) (link *bblock* after)))
       (setf *bblock* more)
       (lower rhs)
       (link *bblock* after)
       (setf *bblock* after))
     nil)
    ((:eq :ne :lt :gt :le :ge)
     (let* ((left (lower-compared lhs lhs))
            (right (lower-compared rhs rhs)))
       (used (list left right) node))
     nil)
    (t (let* ((left (lower-operand lhs))
              (right (lower-operand rhs)))
         (used (list left right) node))
       nil)))

(deflower (:assign lhs rhs)
  (cond ((info node :discard)
         ;; `_ = x`: nothing is read
         (if (place-expr-p rhs) (lower-place rhs nil) (lower rhs)))
        (t (lower-assign lhs (lower-operand rhs) node)))
  nil)

(deflower (:op-assign op lhs rhs)
  (cond ((or (info node :op-method) (info node :library-op) (eq (info node :op) :concat))
         ;; `add_assign(&mut self, ..)`: the place is lent to the method, when
         ;; the right side has been worked out
         (let* ((spot (lower-place lhs t))
                (held (reserve spot node))
                (right (lower-operand rhs)))
           (when (spot-root spot) (activate spot held node node))
           (used (list right) node)))
        (t
         ;; `n += 1` is `n = n + 1`, with the right side worked out first
         (let* ((right (lower-operand rhs))
                (spot (lower-place lhs t))
                (root (spot-root spot)))
           (used (list right) node)
           (when root
             (note :use root lhs)
             ;; (read and then written to, and rustc says one thing of the
             ;; two: of the reading, if that is wrong)
             (note :access root (spot-legs spot) :update node spot)))))
  nil)

(deflower (:block stmts tail &optional unsafe)
  (let* ((back *bthis*)
         (scope (make-bscope node))
         (value (let ((*bscopes* (cons scope *bscopes*)))
                  (mapc #'lower-statement stmts)
                  (and tail (lower-with back tail)))))
    (cond ((null (bscope-vars scope)) value)
          (t
           ;; what the block's value holds waits while the block's variables go
           (let ((temp (and tail (kept value (ty-of tail)))))
             (leave-scope scope :end)
             (and temp (held-by temp)))))))

(defun result-place (node)
  "A place for the value of NODE, which is worked out on one of several
ways through it: NIL if a value of its type holds nothing."
  (let ((ty (ty-of node)))
    (and ty (holds-p ty)
         (let ((temp (make-btemp ty)))
           (local-number temp)
           temp))))

(defun result-of (dest)
  (and dest (held-by dest)))

(defun lower-into (dest node &optional back)
  "Go over NODE, one of the ways that the value which DEST is for comes
about. BACK is what is wanted of it: see *BBACK*."
  (let ((value (lower-with back node)))
    (when dest (define dest value t))))

(defun lower-condition (condition then else)
  "Go over CONDITION, which decides where the code goes on: in the block
THEN if it holds, in ELSE if it does not. `a && b`, `a || b` and `!a` are not
worked out to a `bool` first: each part of them decides."
  (cond ((and (eq (car condition) :binary) (member (second condition) '(:and :or)))
         (destructuring-bind (op lhs rhs) (cdr condition)
           (let ((more (fresh-block)))
             (if (eq op :and)
                 (lower-condition lhs more else)
                 (lower-condition lhs then more))
             (setf *bblock* more)
             (lower-condition rhs then else))))
        ((and (eq (car condition) :unary) (eq (second condition) :not)
              (eq (prune (ty-of (third condition))) :bool))
         (lower-condition (third condition) else then))
        ((eq (car condition) :chain-let)
         (destructuring-bind (pat scrutinee) (cdr condition)
           (let ((subject (lower-scrutinee scrutinee)) (matched (fresh-block)))
             (link *bblock* matched)
             (unless (irrefutable-p pat) (link *bblock* else))
             (setf *bblock* matched)
             (bind-subject pat subject)
             (link *bblock* then))))
        ;; (rustc has the way on where it does not hold first: see BLOCK-PLACES)
        (t (lower condition)
           (link *bblock* else)
           (link *bblock* then))))

(deflower (:if condition then else)
  (let ((then-block (fresh-block)) (else-block (fresh-block)) (after (fresh-block))
        (dest (result-place node))
        (back *bthis*))
    (lower-condition condition then-block else-block)
    (setf *bblock* then-block)
    (lower-into dest then back)
    (link *bblock* after)
    (setf *bblock* else-block)
    (when else (lower-into dest else back))
    (link *bblock* after)
    (setf *bblock* after)
    (result-of dest)))

;;; ------------------------------------------------------------------
;;; Patterns

(defstruct (subject (:constructor make-subject (root way value type &optional spot)))
  root                                  ; the local that is matched where it is, or a part of which is
  way                                   ; the way from ROOT to what is matched
  value                                 ; or: what the value that is matched holds
  type
  spot)                                 ; the SPOT that it is, if it is matched where it is

(defun lower-scrutinee (expr)
  "Go over EXPR, which a pattern is matched against where it is. => the
SUBJECT that it is."
  (cond ((place-expr-p expr)
         (let ((spot (lower-place expr nil)))
           (when (spot-root spot) (note :use (spot-root spot) expr))
           (make-subject (spot-root spot) (spot-way spot) nil (ty-of expr) spot)))
        (t (let ((temp (lower-operand expr)))
             (used (list temp) expr)
             (make-subject nil nil (and temp (held-by temp)) (ty-of expr))))))

(defun binder-ways (pat)
  "The variables of the pattern PAT, each with the way to the part that it
names from what PAT is matched against: ((binder . legs) ...). A pattern that
takes a value apart looks through the references to it, and so the way does.
\(The checker of moves goes over a pattern so too: see BIND-PATTERN.)"
  (let ((found '()))
    (labels ((walk (pat way)
               (flet ((part (sub inner &rest legs)
                        (walk sub (append inner legs))))
                 (case (car pat)
                   ((:p-wild :p-rest :p-lit :p-range :p-path) nil)
                   (:p-bind
                    (unless (info pat :as-path)
                      (when (fifth pat) (walk (fifth pat) way))
                      (push (cons pat way) found)))
                   (:p-ref
                    (part (third pat) way
                          (make-leg :deref (if (second pat) :mut :shared)
                                    (ty-of pat) (ty-of (third pat)))))
                   (:p-or (dolist (alt (second pat)) (walk alt way)))
                   (t
                    (let ((inner (append way
                                         (place-legs (through-references (make-place nil) (ty-of pat)))))
                          (from (behind-references (ty-of pat))))
                      (case (car pat)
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
                                            (append inner (list (make-leg :variant variant from from)))
                                            inner)))
                           (loop for sub in (third pat)
                                 for i in (info pat :indices)
                                 when i do (part sub within
                                                 (if fields
                                                     (make-leg :field (nth i fields) from (ty-of sub))
                                                     (make-leg :payload kind from (ty-of sub)))))))
                        (:p-struct
                         (let* ((variant (info pat :variant))
                                (within (if variant
                                            (append inner
                                                    (list (make-leg :variant (variant-name variant)
                                                                    from from)))
                                            inner)))
                           (loop for (nil sub) in (third pat)
                                 do (part sub within
                                          (make-leg :field (info sub :field) from (ty-of sub))))))
                        (:p-slice
                         (loop for sub in (second pat)
                               for i from 0
                               do (part sub inner
                                        (make-leg :element (if (rest-pattern-p sub) :rest i)
                                                  from (ty-of sub))))))))))))
      (walk pat '()))
    (nreverse found)))

(defun pattern-way-p (legs)
  "Can a pattern go the way LEGS to a part of what it is matched against,
and lend it? Not through a pointer that is not Rust's own to look through."
  (every (lambda (leg)
           (or (not (deref-leg-p leg)) (member (leg-what leg) '(:shared :mut :box))))
         legs))

(defun bind-subject (pat subject)
  "PAT is matched against SUBJECT: its variables are variables from here on,
each with what it holds. One that is given the whole of what is matched
holds what that holds. One that is given a part holds that too if there is
one lifetime in it all, and nothing otherwise. One that is a reference to the
part that it names -- it is written with `ref`, or what is matched is what a
reference refers to -- borrows the part, where what is matched is in a
variable: as `&slot.0` would, or `&mut slot.0`."
  (let* ((whole (if (subject-root subject)
                    (place-value (subject-root subject) (subject-way subject) (subject-type subject))
                    (subject-value subject)))
         (type (subject-type subject))
         (spot (subject-spot subject))
         (ways (and spot (var-p (spot-root spot)) (binder-ways pat))))
    (labels ((part (pat)
               (let* ((var (info pat :var)) (mode (info pat :mode))
                      (way (assoc pat ways)))
                 (cond ((eq mode :move)
                        (rehomed (all-held whole) type (var-type var)))
                       ((and way (pattern-way-p (cdr way)))
                        (lend-spot (extended-spot spot (cdr way)) (eq mode :ref-mut) pat))
                       ;; a reference to a part of what a reference refers to:
                       ;; it was lent what that was
                       ((and (ref-type-p (prune type))
                             (not (holds-p (third (prune type)))))
                        (and (car whole) (cons (car whole) nil)))
                       (t nil))))
             (bind (pat top)
               (case (car pat)
                 (:p-bind
                  (cond ((info pat :as-path))
                        (t (when (fifth pat) (bind (fifth pat) nil))
                           (declared (info pat :var) pat)
                           (define (info pat :var)
                               (if (and top (eq (info pat :mode) :move) (null (fifth pat)))
                                   whole
                                   (part pat))
                             t))))
                 (:p-or (dolist (alt (second pat)) (bind alt top)))
                 (t (dolist (binder (pattern-binders pat))
                      (unless (info binder :as-path)
                        (declared (info binder :var) binder)
                        (define (info binder :var) (part binder) t)))))))
      (bind pat t))))

(defun block-of (node)
  "NODE if it is a block: the variables of a pattern go where the block that
they are for ends."
  (and (eq (car node) :block) node))

(deflower (:if-let pat scrutinee then else)
  (let ((back *bthis*)
        (subject (lower-scrutinee scrutinee))
        (then-block (fresh-block)) (else-block (fresh-block)) (after (fresh-block))
        (dest (result-place node))
        (scope (make-bscope (block-of then))))
    (link *bblock* then-block)
    ;; (no way round a pattern that always matches: a way that the code
    ;; cannot take is not one that anything is found wrong on)
    (unless (irrefutable-p pat) (link *bblock* else-block))
    (setf *bblock* then-block)
    (let ((*bscopes* (cons scope *bscopes*)))
      (bind-subject pat subject)
      (lower-into dest then back))
    (leave-scope scope :end)
    (link *bblock* after)
    (setf *bblock* else-block)
    (when else (lower-into dest else back))
    (link *bblock* after)
    (setf *bblock* after)
    (result-of dest)))

(defun take-what-was-lent (pat subject)
  "The guard of an arm has held: what PAT takes of SUBJECT is taken only now,
and nothing of it may be lent still, to what a `let` of the guard has bound."
  (let* ((spot (subject-spot subject))
         (ways (and spot (binder-ways pat))))
    (dolist (binder (pattern-binders pat))
      (let ((var (info binder :var)) (way (assoc binder ways)))
        (when (and var (eq (info binder :mode) :move)
                   (let ((ty (var-type var))) (or (moved-type-p ty) (mut-ref-p ty))))
          (note :access var '() :move binder
                (if way
                    (extended-spot spot (cdr way))
                    (make-spot nil nil nil nil nil nil (var-type var)))))))))

(deflower (:match scrutinee arms)
  (let* ((back (back-for-arms *bthis* node (mapcar #'third arms)))
         (subject (lower-scrutinee scrutinee))
         (after (fresh-block))
         (dest (result-place node))
         (candidate *bblock*)
         ;; the first arm that, with those before it, leaves nothing unmatched
         (last-come-to (arms-covered-at node)))
    (loop for (pat guard body) in arms
          for i from 0
          do (let ((arm (fresh-block)) (next (fresh-block))
                   (scope (make-bscope (block-of body))))
               (link candidate arm)
               (setf *bblock* arm)
               (let ((*bscopes* (cons scope *bscopes*)))
                 (bind-subject pat subject)
                 (when guard
                   (let ((held (fresh-block)))
                     (lower-condition guard held next)
                     (setf *bblock* held)
                     (when (let-in-p guard) (take-what-was-lent pat subject))))
                 (lower-into dest body back))
               (leave-scope scope :end)
               (link *bblock* after)
               ;; the arms after those that leave nothing unmatched are not
               ;; come to
               (unless (and last-come-to (>= i last-come-to))
                 (link candidate next))
               (setf candidate next)))
    (setf *bblock* after)
    (result-of dest)))

(deflower (:matches scrutinee pat guard)
  (let ((subject (lower-scrutinee scrutinee))
        (matched (fresh-block)) (after (fresh-block)))
    (link *bblock* matched)
    (unless (irrefutable-p pat) (link *bblock* after))
    (setf *bblock* matched)
    (let ((scope (make-bscope nil)))
      (let ((*bscopes* (cons scope *bscopes*)))
        (bind-subject pat subject)
        (when guard (lower guard)))
      (leave-scope scope :end))
    (link *bblock* after)
    (setf *bblock* after)
    nil))

;;; ------------------------------------------------------------------
;;; Loops

(defun lower-loop (node turn)
  "Lay out a loop. TURN goes over one turn of it, from the block that every
turn starts in: it is given the block that the code goes on in after the
loop."
  (let* ((head (fresh-block)) (exit (fresh-block))
         (dest (result-place node))
         ;; (a `loop` alone has a value, of what it is left with)
         (back (and (eq (car node) :loop) *bthis*))
         (blame (and back (eq (car back) :shared) (make-blame nil)))
         (frame (make-bloop (info node :lp) exit head dest *bscopes*
                            (if blame (append back (list blame)) back))))
    (link *bblock* head)
    (setf *bblock* head)
    (note :unwind)                      ; (rustc takes it that a loop can be left so: see UNWINDS-P)
    (let ((*bloops* (cons frame *bloops*)))
      (funcall turn exit))
    (link *bblock* head)
    ;; see KEEPS-REGION-P: the values that it is left with come together
    (when (and blame (member nil (rest (reverse (bloop-kept frame)))))
      (setf (blame-node blame) node))
    (setf *bblock* exit)
    (result-of dest)))

(deflower (:loop body label)
  (lower-loop node (lambda (exit) (declare (ignore exit)) (lower body))))

(deflower (:while condition body label)
  (lower-loop node (lambda (exit)
                     (let ((inside (fresh-block)))
                       (lower-condition condition inside exit)
                       (setf *bblock* inside)
                       (lower body)))))

(deflower (:while-let pat scrutinee body label)
  (lower-loop node (lambda (exit)
                     (let ((subject (lower-scrutinee scrutinee))
                           (inside (fresh-block))
                           (scope (make-bscope (block-of body))))
                       (link *bblock* inside)
                       (unless (irrefutable-p pat) (link *bblock* exit))
                       (setf *bblock* inside)
                       ;; the variables of the pattern are new at each turn
                       (let ((*bscopes* (cons scope *bscopes*)))
                         (bind-subject pat subject)
                         (lower body))
                       (leave-scope scope :end)))))

(defun iterator-drops-p (expr)
  "Has Rust something to do when what a `for` loop over EXPR goes round with
goes? It has if that owns what it gives out: `for x in v`, `v.into_iter()`,
`v.drain(..)`, and what is made of one of those."
  (let ((ty (prune (ty-of expr))))
    (cond ((not (eq (type-head ty) :iter)) (rust-drops-p ty))
          ((eq (car expr) :method-call)
           (let* ((recv (second expr))
                  (recv-type (prune (ty-of recv))))
             (cond ((eq (type-head recv-type) :iter) (iterator-drops-p recv))
                   ((member (third expr) '("into_iter" "drain" "into_keys" "into_values")
                            :test #'string=)
                    (rust-drops-p recv-type)))))
          (t nil))))

(deflower (:for pat iter body label)
  ;; the iterator is kept for as long as the loop goes round, and asked for
  ;; the next value at each turn: and it goes however the loop is left
  (let ((around (make-bscope nil (iterator-drops-p iter))))
    (let ((*bscopes* (cons around *bscopes*)))
      (lower-for node pat iter body))
    (leave-scope around :end)
    nil))

(defun lower-for (node pat iter body)
  (let* ((iterator (lower-operand iter))
         (iter-type (prune (ty-of iter)))
         (item-type (prune (ty-of pat)))
         ;; what each of the things that it gives holds
         (items (and iterator
                     (cond ((eq (type-head iter-type) :iter) (list (cons iterator :own)))
                           ;; `for x in &v`: references into what was lent
                           ((ref-type-p iter-type)
                            (and (collection-type-p (third iter-type))
                                 (list (cons iterator :own))))
                           ;; `for x in v`: what the collection held. (Each
                           ;; is a whole thing of the type that it holds, and
                           ;; so of every lifetime that it has.)
                           ((collection-type-p iter-type)
                            (all-held (held-by iterator)))))))
    (lower-loop node (lambda (exit)
                       (let ((inside (fresh-block))
                             (scope (make-bscope (block-of body))))
                         (used (list iterator) iter)
                         (link *bblock* exit)
                         (link *bblock* inside)
                         (setf *bblock* inside)
                         (let ((*bscopes* (cons scope *bscopes*)))
                           (bind-subject pat (make-subject nil nil
                                                           (and items
                                                                (if (ref-type-p item-type)
                                                                    (cons items nil)
                                                                    (cons nil items)))
                                                           item-type))
                           (lower body))
                         (leave-scope scope :end))))))

(deflower (:labeled-block label body)
  (let* ((exit (fresh-block))
         (dest (result-place node))
         (back *bthis*)
         (blame (and back (eq (car back) :shared) (make-blame nil)))
         (frame (make-bloop (info node :lp) exit nil dest *bscopes*
                            (if blame (append back (list blame)) back)))
         (tail (and (eq (car body) :block) (third body))))
    (let ((*bloops* (cons frame *bloops*)))
      (lower-into dest body (bloop-back frame)))
    ;; see KEEPS-REGION-P: what it is left with and what it ends with come
    ;; together. (Where rustc says that a block hands something back, it
    ;; points at what the block ends with.)
    (when blame
      (when tail (push (keeps-region-p tail) (bloop-kept frame)))
      (when (member nil (rest (reverse (bloop-kept frame))))
        (setf (blame-node blame) (or tail node))))
    (link *bblock* exit)
    (setf *bblock* exit)
    (result-of dest)))

(defun find-loop-frame (node)
  (find (info node :lp) *bloops* :key #'bloop-lp))

(deflower (:break label value)
  (let ((frame (find-loop-frame node)))
    (cond ((and value frame)
           (when (bloop-back frame)
             (push (keeps-region-p value) (bloop-kept frame)))
           (lower-into (bloop-dest frame) value (bloop-back frame)))
          (value (lower value)))
    (when frame
      (leave-scopes (ldiff *bscopes* (bloop-scopes frame)) (cons :break frame))
      (link *bblock* (bloop-exit frame))))
  (nowhere)
  nil)

(deflower (:continue label)
  (let ((frame (find-loop-frame node)))
    (when (and frame (bloop-head frame))
      (leave-scopes (ldiff *bscopes* (bloop-scopes frame)) (cons :continue frame))
      (link *bblock* (bloop-head frame))))
  (nowhere)
  nil)

(deflower (:return value)
  (when value (lower-with (handed-back value) value))
  (leave-scopes *bscopes* :return)
  (nowhere)
  nil)

;;; ------------------------------------------------------------------
;;; Statements

(defun lower-statement (stmt)
  (let ((*btemps* (list nil)))
    (ecase (car stmt)
      (:item nil)
      (:expr (lower (second stmt)))
      (:let
       (destructuring-bind (pat syn init else-block) (cdr stmt)
         (declare (ignore syn))
         (cond ((null init)
                ;; a variable with no value yet: and not the one that was here
                ;; the last time round, if this is in a loop
                (dolist (binder (pattern-binders pat))
                  (let ((var (info binder :var)))
                    (when var
                      (declared var binder)
                      (define var nil t)))))
               ((and (eq (car pat) :p-bind) (info pat :var) (eq (info pat :mode) :move)
                     (null (fifth pat)) (null else-block))
                ;; `let x = init;`
                (let ((var (info pat :var)))
                  (declared var pat)
                  (when (eq (car init) :closure)
                    (push (cons var init) (car *bclosures*)))
                  (define var (lower init) t)
                  ;; (to rustc, a use: what the variable was given is stored in it)
                  (note :use var pat :stored)))
               (t
                (let ((subject (lower-scrutinee init)))
                  (when else-block
                    (let ((matched (fresh-block)) (otherwise (fresh-block)))
                      (link *bblock* matched)
                      (unless (irrefutable-p pat) (link *bblock* otherwise))
                      (setf *bblock* otherwise)
                      (lower else-block)
                      (setf *bblock* matched)))
                  (bind-subject pat subject)))))))
    ;; the values in no variable that were lent in the statement go as it ends
    (dolist (temp (car *btemps*))
      (note :unwind)                    ; (it is dropped: see UNWINDS-P)
      (note :gone temp stmt :end))))

;;; ------------------------------------------------------------------
;;; Calls

(deflower (:call callee args)
  (case (info node :call)
    (:rewrite (lower (info node :rewrite)))
    ;; `Some(n)`, `Shape::Circle(r)`: what is put together holds what its parts do
    ((:some :ok :err :variant :struct) (lower-call-parts args node))
    (:funcall
     (if (place-expr-p callee)
         (let ((spot (lower-place callee nil)))
           (when (spot-root spot) (note :use (spot-root spot) callee)))
         (lower callee))
     (lower-call-parts args node :call)
     nil)
    ;; a function, the program's own or the library's: its signature says
    (t (lower-own-call args node (call-flow node)))))

(defun collection-type-p (ty)
  "Is TY one of the library's types that hold values of the types they are
made of, and nothing else?"
  (let ((ty (prune ty)))
    (and (consp ty)
         (or (member (car ty) '(:vec :array :option :result :box :tuple))
             (and (eq (car ty) :std)
                  (member (second ty) '(hash-map hash-set btree-map btree-set
                                        vec-deque linked-list binary-heap)))))))

(defun lower-receiver (node recv)
  "Go over RECV, which the method call NODE is made on. => (values how temp
spot). HOW is :VALUE if the receiver's value is handed to the method: it
waits in TEMP, if it holds anything. :LENT, if the method is lent the
receiver: the place SPOT if it is in one, and TEMP is where the reference
waits. :TO-LEND, if the method is lent the place SPOT to write to, which it
is not until the arguments have been worked out. :TEMPORARY, if the method is
lent a value that is in no variable: it waits in TEMP. NIL if none of these
is known to be so."
  (let ((kind (info node :self-kind))
        (recv-type (resolve (ty-of recv)))
        (self-type (resolve (info node :self-type))))
    (cond ((and (not (place-expr-p recv))
                ;; (a value in no variable that has a place of its own is lent
                ;; as a variable is: see LOST-TEMPORARY)
                (not (and (member kind '(:ref :mut)) (certain-temporary-p recv))))
           (let ((temp (lower-operand recv)))
             (cond ((not (member kind '(:ref :mut))) (values :value temp))
                   ;; a reference that the method is handed as it is; or as one to
                   ;; what that derefs to, the `[T]` of a `&Vec<T>`, which is
                   ;; lent for as long
                   ((and (ref-type-p recv-type)
                         (loop for ty = (third recv-type) then (method-deref ty)
                               while ty thereis (equal (resolve ty) self-type)))
                    (values :lent temp))
                   ;; a value in no variable, which the method is lent
                   (t (values :temporary temp)))))
          ((eq kind :ref)
           (let ((spot (lower-place recv nil self-type t)))
             (when (spot-root spot) (note :use (spot-root spot) node))
             (values :lent
                     (kept (lend-spot spot nil node) (list :ref nil (spot-type spot)))
                     spot)))
          ((eq kind :mut)
           (values :to-lend nil (lower-place recv t self-type t)))
          ;; `self`, and the receiver is one: it is given to the method. (A Box
          ;; of an iterator is one.) But a `&mut` in a place is lent anew, as it
          ;; is where one is passed: the `rows.into_iter()` of a `&mut Vec`.
          ((or (equal recv-type self-type)
               (and (eq (type-head self-type) :iter) (iterator-type-p recv-type)))
           (if (mut-ref-p recv-type)
               (values :to-lend nil (pointed-spot recv t))
               (values :value (lower-operand recv))))
          ;; `self`, and the receiver is a pointer to one: what is done with
          ;; what it points at is not looked into
          (t (let ((spot (lower-place recv nil)))
               (when (spot-root spot) (note :use (spot-root spot) recv))
               (values nil nil))))))

(deflower (:method-call recv name targs args)
  (cond ((info node :range-contains)
         (lower recv)
         (lower-parts args node :call)
         nil)
        (t (multiple-value-bind (how temp spot) (lower-receiver node recv)
             (let* ((held (and (eq how :to-lend) (reserve spot node)))
                    (waiting (lower-arguments args)))
               ;; a place that is lent to be written to is lent when the
               ;; arguments have been worked out, and not before
               (when (and (eq how :to-lend) (spot-root spot))
                 (setf temp (activate spot held node node)))
               (multiple-value-bind (temps spots) (arguments-ready waiting node)
                 (used (cons temp temps) node :call)
                 (given-to-a-thread node args temps)
                 (let ((flow (call-flow node))
                       (all (cons (if (eq how :temporary)
                                      ;; (a value in no variable, lent for the
                                      ;; call alone)
                                      (and temp
                                           (kept (cons nil (all-held (held-by temp)))
                                                 (list :ref nil (ty-of recv))))
                                      temp)
                                  temps)))
                   (when flow
                     (flow-stores flow all (cons (and (member how '(:to-lend :lent)) spot)
                                                 spots)
                                  node)
                     (flow-result flow all node
                                  (cons (case how
                                          ((:to-lend :lent) spot)
                                          (:temporary temp))
                                        spots))))))))))

(deflower (:macro name args &optional texts)
  (flet ((formatted (node)
           ;; each argument once, in the order they are written; then the
           ;; variables that the string itself names. Each is lent to what
           ;; writes it out, and all of them until that is done
           (let ((seen '()) (temps '()))
             (flet ((borrow (expr)
                      (unless (member expr seen)
                        (push expr seen)
                        (push (if (place-expr-p expr)
                                  (kept (lower-borrow expr nil (if (node-loc expr) expr node))
                                        (list :ref nil (ty-of expr)))
                                  (lower-operand expr))
                              temps))))
               (mapc #'borrow (info node :format-args))
               (dolist (piece (info node :format))
                 (when (consp piece)
                   (destructuring-bind (expr spec) (cdr piece)
                     (dolist (key '(:width :precision))
                       (when (consp (getf spec key)) (borrow (second (getf spec key)))))
                     (borrow expr)))))
             (used temps node :call))))
    (string-case name
      (("println" "print" "eprintln" "eprint" "format" "format_args"
        "panic" "unreachable" "todo" "unimplemented")
       (formatted node)
       nil)
      (("write" "writeln")
       (let ((writer (first args)))
         (cond ((info node :expansion) (lower (info node :expansion)))
               (t (if (place-expr-p writer)
                      (let ((spot (lower-place writer t)))
                        (when (spot-root spot) (note :use (spot-root spot) writer)))
                      (lower writer))
                  (formatted node)
                  nil))))
      ;; what is to be said if it fails is worked out only if it does, and
      ;; then the code goes no further
      (("assert" "debug_assert")
       (let ((passed (fresh-block)) (failed (fresh-block)))
         (lower-condition (first args) passed failed)
         (setf *bblock* failed)
         (when (info node :message) (lower (info node :message)))
         (setf *bblock* passed))
       nil)
      (("assert_eq" "assert_ne" "debug_assert_eq" "debug_assert_ne")
       (let* ((left (lower-compared (first args) node))
              (right (lower-compared (second args) node))
              (passed (fresh-block)) (failed (fresh-block)))
         (used (list left right) node)
         (link *bblock* passed)
         (link *bblock* failed)
         (setf *bblock* failed)
         (when (info node :message) (lower (info node :message)))
         (used (list left right) node)
         (setf *bblock* passed))
       nil)
      ("vec" (lower-parts args node))
      ("dbg" (lower (or (info node :expansion) (first args))))
      ("lisp" nil)
      (t (lower (info node :expansion))))))

;;; ------------------------------------------------------------------
;;; Closures

;;; The body of a closure runs later, and maybe often: it is a body of its
;;; own, and is gone over as one. What it does with the places of the code
;;; around it says what the closure takes of them where it is written: a place
;;; that the body only reads is lent to the closure to be read; one that it
;;; writes to, or lends to be written to, is lent to be written to; one that
;;; it moves out of is given to it. A `move` closure is given them all. The
;;; rules for how much of a place is taken are Rust's: no more than the body
;;; names, so that one field can be lent to a closure and another used beside
;;; it; but never one element of an array, nor less than what a reference
;;; that is only read through refers to, nor a part of what is taken by value
;;; that a pointer would have to be gone through to reach.

(defstruct (capture (:constructor make-capture (closure root way mode use)))
  closure                               ; the closure
  root                                  ; the variable of the code around it that it takes, or a part of
  way                                   ; LEGs: the way from ROOT to what it takes
  mode                                  ; :SHARED, lent to be read; :MUT, to be written to; :UNIQUE, the
                                        ; same through a `&mut` that is not `mut` (see UNIQUE-CAPTURE-P);
                                        ; :VALUE, given to it
  use                                   ; the expression in the body that it is taken for
  (why nil))                            ; the one that asks for more than USE does, where one does

(defun capture-rank (mode)
  (ecase mode (:shared 0) ((:mut :unique) 1) (:value 2)))

(defun deref-leg-p (leg)
  (eq (leg-kind leg) :deref))

(defun way-within-p (a b)
  "Is the way A the way B, or the way to what B leads to a part of?"
  (and (<= (length a) (length b))
       (every (lambda (x y) (eq (legs-meet x y) :same)) a b)))

(defun taken-way (way mode)
  "As much of WAY as a closure takes, which does with the place at its end
what MODE says."
  ;; an array is taken whole
  (let ((index (position :index way :key #'leg-kind)))
    (when index (setf way (subseq way 0 index))))
  (ecase mode
    (:shared
     ;; what is read through a `&` is lent to it there: whatever lies beyond
     ;; can only be read through it
     (let ((last (position-if (lambda (leg) (and (deref-leg-p leg) (eq (leg-what leg) :shared)))
                              way :from-end t)))
       (when last (setf way (subseq way 0 (1+ last))))))
    (:mut)
    (:value
     ;; what a pointer points at is not taken from it: the pointer is
     (let ((first (position-if #'deref-leg-p way)))
       (when first (setf way (subseq way 0 first))))
     ;; nor is a part of what has a `drop` of its own
     (let ((whole (position-if (lambda (leg) (drop-impl-p (leg-from leg))) way)))
       (when (and whole (moved-type-p (leg-to (car (last way)))))
         (setf way (subseq way 0 whole))))))
  way)

(defun closure-in-type-p (ty)
  "Can a value of the type TY be a closure, or have one in it? Of a closure
that is copied out of a place it is not known here whether it is Copy, as the
type says: one that owns what it took is not, and is moved; nor is an `impl
FnMut(u8)`, which may be either."
  (let ((ty (prune ty)))
    (and (consp ty)
         (case (car ty)
           (:fn (not (unsafe-fn-type-p ty)))
           (:tuple (cl:some #'closure-in-type-p (cdr ty)))
           ((:array :option) (closure-in-type-p (second ty)))
           (:result (or (closure-in-type-p (second ty)) (closure-in-type-p (third ty))))
           (t nil)))))

(defun in-written-order (accesses)
  "ACCESSES, events of a body, in the order that what they are for is written
in. (The blocks of a body are not made in that order: the one that the code
goes on in after an `if` is made before those inside it.)"
  (let ((last (cons 0 0)))
    (mapcar #'cdr
            (stable-sort (mapcar (lambda (event)
                                   (let* ((spot (sixth event))
                                          (loc (or (and (spot-expr spot) (expr-start (spot-expr spot)))
                                                   (expr-start (fifth event)))))
                                     (when loc (setf last loc))
                                     (cons last event)))
                                 accesses)
                         (lambda (a b)
                           (or (< (car a) (car b))
                               (and (= (car a) (car b)) (< (cdr a) (cdr b)))))
                         :key #'car))))

(defun lent-again (spot)
  "The way to the place SPOT, a reference that the body of a closure reads, as
far as it is taken for. Where it is known that a `&` is wanted, as by a `fn
width(text: &str)` that is handed `text`, what the reference refers to is lent
anew, as by `&*text`: the closure is lent that, and so nothing of the variable.
It is the variable that `let t = text;` or `Some(text)` reads."
  (let ((type (prune (spot-type spot))) (expr (spot-expr spot)))
    (if (and expr (ref-type-p type) (not (second type)) (info expr :lent-again))
        (append (spot-way spot) (list (make-leg :deref :shared type (third type))))
        (spot-way spot))))

(defun captures-of (closure accesses move)
  "What CLOSURE takes of the code around it, ACCESSES being what its body
does with places, in the order written: CAPTUREs, in the order that the
variables are named in. Of a place and a part of it, the place is taken, in
the way that asks for most."
  (let ((depth (info closure :depth))
        (captures '()))
    (dolist (event accesses captures)
      (destructuring-bind (root legs kind site spot) (cdr event)
        (declare (ignore legs))
        (when (and (tracked-var-p root) depth (< (var-depth root) depth)
                   (eq (spot-root spot) root))
          (let* ((inner (spot-capture spot)) ; a closure in the body takes it, and so this one does
                 (mode (if (taken-whole-p root move)
                           :value
                           (ecase kind
                             ;; (a closure that is copied out may be moved
                             ;; out: then nothing is lent)
                             (:read (if (closure-in-type-p (spot-type spot)) :value :shared))
                             (:shared :shared)
                             ((:mut :write :update :reserve :activate :unique) :mut)
                             (:move :value))))
                 (way (taken-way (if (eq kind :read) (lent-again spot) (spot-way spot)) mode))
                 (use (cond (inner (capture-use inner))
                            ((and (spot-expr spot) (expr-start (spot-expr spot))) (spot-expr spot))
                            (t site)))
                 (why (and inner (capture-why inner)))
                 (same (remove root captures :key #'capture-root :test-not #'eq))
                 (whole (find-if (lambda (capture) (way-within-p (capture-way capture) way)) same)))
            (cond (whole
                   ;; it, or what it is a part of, is taken already
                   (when (> (capture-rank mode) (capture-rank (capture-mode whole)))
                     (setf (capture-mode whole) mode)
                     (if (= (length (capture-way whole)) (length way))
                         (setf (capture-use whole) use
                               (capture-why whole) why)
                         (setf (capture-why whole) (or why use)))))
                  (t
                   (let ((new (make-capture closure root way mode use)))
                     (setf (capture-why new) why)
                     ;; the parts of it that were taken are taken with it
                     (dolist (part same)
                       (when (way-within-p way (capture-way part))
                         (when (> (capture-rank (capture-mode part)) (capture-rank (capture-mode new)))
                           (setf (capture-mode new) (capture-mode part)
                                 (capture-why new) (or (capture-why part) (capture-use part))))
                         (setf captures (remove part captures))))
                     (setf captures (append captures (list new))))))))))))

(defun reference-lent (root gone)
  "What the reference was lent that is looked through after the legs GONE,
the latest first, from ROOT: as LOWER-PLACE has it."
  (cond ((null root) nil)
        ((null gone) (list (cons root :own)))
        ((= 1 (lifetimes-in (enclosing-type root gone))) (list (cons root :inner)))
        (t nil)))

(defun extended-spot (spot more)
  "The SPOT that the place is which the legs MORE lead to from the place
SPOT: what LOWER-PLACE makes of the place written out, where nothing is
called on the rest of the way."
  (let ((root (spot-root spot))
        (legs (reverse (spot-legs spot)))
        (gone (reverse (spot-way spot)))
        (behind (spot-behind spot))
        (lent (spot-lent spot))
        (place (spot-place spot)))
    (dolist (leg more)
      (cond ((and (deref-leg-p leg) (eq (leg-what leg) :shared))
             (setf lent (reference-lent root gone)
                   behind t))
            (t
             (when (and (deref-leg-p leg) (eq (leg-what leg) :mut))
               (setf lent (append lent (reference-lent root gone))))
             (unless behind (push leg legs))))
      (push leg gone))
    (make-spot root (reverse legs) (reverse gone) behind lent
               (and place (make-place (place-root place) (append (place-legs place) more)))
               (if more (leg-to (car (last more))) (spot-type spot)))))

(defun retraced (root way)
  "The SPOT that the place at the end of WAY from the variable ROOT is."
  (extended-spot (make-spot root nil nil nil nil (make-place root) (local-type root)) way))

(defun declared-mut-p (var)
  "Was the variable VAR declared `mut`? (`self` is not, where a method is
lent what it is called on.)"
  (if (string= (var-name var) "self")
      (not (ref-type-p (prune (var-type var))))
      (and (var-mut var) t)))

(defun unique-capture-p (capture)
  "Is what CAPTURE lends, to be written to, lent through a variable of the
body that the closure is written in which was not declared `mut`? Then the
variable holds a `&mut`, and it cannot itself be lent to be written to: Rust
lends the closure what it refers to instead, for the closure alone, and
rustc speaks of the closure needing unique access."
  (let ((root (capture-root capture))
        (depth (info (capture-closure capture) :depth)))
    (and depth
         (= (var-depth root) (1- depth))
         (not (declared-mut-p root)))))

(deflower (:closure params ret body &optional move)
  (multiple-value-bind (locals accesses) (closure-body-locals node params ret body)
    (let ((sources '())
          (taken '())
          (captures (captures-of node (in-written-order accesses) move)))
      ;; the variables that the body names are used where the closure is made:
      ;; and rustc points at where the body names one that it takes
      (dolist (var locals)
        (local-number var)
        (let ((capture (find var captures :key #'capture-root)))
          (if capture
              (note :use var (capture-use capture) :captured)
              (note :use var node))))
      (dolist (capture captures)
        (let* ((root (capture-root capture))
               (spot (retraced root (capture-way capture)))
               (ty (spot-type spot))
               (held (ecase (capture-mode capture)
                       (:value
                        (setf (spot-capture spot) capture)
                        (cond ((copy-type-p ty)
                               (note :access root (spot-legs spot) :read node spot))
                              ((or (moved-type-p ty) (mut-ref-p ty))
                               (note :access root (spot-legs spot) :move node spot)))
                        (place-value root (spot-way spot) ty))
                       (:shared
                        (setf (spot-capture spot) capture)
                        (lend-spot spot nil node))
                       (:mut
                        (when (unique-capture-p capture)
                          (setf (capture-mode capture) :unique))
                        (setf (spot-capture spot) capture)
                        (lend-spot spot t node
                                   :kind (if (eq (capture-mode capture) :unique) :unique :mut))))))
          (lent-on-for-good node capture spot held)
          (push (cons (capture-mode capture) ty) taken)
          (setf sources (append sources (all-held held)))))
      ;; (how it takes each thing, and the type of the thing: see CLOSURE-FAULTS)
      (setf (info node :taken) (nreverse taken))
      ;; the closure holds what it borrowed, and what was in what it took
      (and sources (cons nil sources)))))

(defun simple-parameters (patterns)
  "(variable . pattern) for each of PATTERNS, those of a function's
parameters, that is a variable and no more."
  (loop for pat in patterns
        when (and (eq (car pat) :p-bind) (info pat :var) (null (fifth pat))
                  (not (info pat :as-path)))
          collect (cons (info pat :var) pat)))

(defun parameter-variables (item params)
  "(variable . pattern) for each parameter of the function ITEM that is a
variable: PARAMS is its parameters as they are written, and `self` is not
among them."
  (append (and (info item :self-var) (list (cons (info item :self-var) nil)))
          (simple-parameters (mapcar #'first params))))

(defun return-kind (ty)
  "What a body hands back that hands back a value of the type TY, as *BKIND*
says it."
  (let ((ty (and ty (prune ty))))
    (cond ((not (ref-type-p ty)) :plain)
          ((second ty) :mut)
          (t :shared))))

(defun closure-body-locals (node params ret body)
  "Go over the body of the closure NODE as the body that it is, and say what
is wrong in it. => (values locals accesses): the variables of the code around
the closure that its body does something with; and the events of the body
that are uses of places."
  (let ((depth (info node :depth))
        (fn-type (prune (ty-of node))))
    (setf (info node :lent-for-good) nil)
    (multiple-value-bind (locals accesses)
        (check-borrows-in (lambda ()
                            (dolist (param params)
                              (dolist (binder (pattern-binders (first param)))
                                (let ((var (info binder :var)))
                                  (when var (define var nil t)))))
                            (lower-with (handed-back body) body))
                          :params (simple-parameters (mapcar #'first params))
                          ;; (with no type written for what it hands
                          ;; back, nothing is wanted of its parts)
                          :kind (return-kind (and ret (eq (type-head fn-type) :fn)
                                                  (third fn-type)))
                          :body body
                          :closure node)
      (values (remove-if-not (lambda (local) (and (var-p local) depth (< (var-depth local) depth)))
                             locals)
              accesses))))

;;; ------------------------------------------------------------------
;;; What is still to be used, and what holds what

(defun settle-blocks ()
  "The events of each block, in the order they happen."
  (loop for block across *bblocks*
        do (setf (bblock-events block) (coerce (reverse (bblock-events block)) 'simple-vector))))

(defun reached-blocks ()
  "The blocks that the code can get to, in the order they were made."
  (let ((seen (make-array (length *bblocks*) :initial-element nil))
        (stack (list (aref *bblocks* 0))))
    (loop while stack
          do (let ((block (pop stack)))
               (unless (aref seen (bblock-index block))
                 (setf (aref seen (bblock-index block)) t)
                 (dolist (next (bblock-next block)) (push next stack)))))
    (loop for block across *bblocks*
          when (aref seen (bblock-index block)) collect block)))

(defun live-before (event live)
  "The locals still to be used before EVENT, LIVE being those after it.
Where a local is given a value, the locals that the value is taken from are
still to be used if the local is from then on, and not otherwise: what the
value of a block holds waits in one while the block's variables go, and
whether that matters is a matter of whether anything reads the value where
it is put. (To rustc there is no such local: the block's value is worked out
where it is wanted. And nothing reads the value of a statement.)"
  (flet ((with-sources (live sources)
           (dolist (source sources live)
             (when (consp source)
               (setf live (logior live (ash 1 (local-number (car source)))))))))
    (case (car event)
      ((:use :return) (logior live (ash 1 (local-number (second event)))))
      (:def (let* ((bit (ash 1 (local-number (second event))))
                   (before (logandc2 live bit)))
              (if (logtest live bit)
                  (with-sources (with-sources before (third event)) (fourth event))
                  before)))
      (:add (if (logbitp (local-number (second event)) live)
                (with-sources live (third event))
                live))
      (t live))))

(defun live-after-block (block)
  (let ((live 0))
    (dolist (next (bblock-next block) live)
      (setf live (logior live (bblock-live next))))))

(defun work-out-liveness (blocks)
  (let ((changed t))
    (loop while changed
          do (setf changed nil)
             (dolist (block (reverse blocks))
               (let ((live (live-after-block block))
                     (events (bblock-events block)))
                 (loop for i from (1- (length events)) downto 0
                       do (setf live (live-before (aref events i) live)))
                 (unless (= live (bblock-live block))
                   (setf (bblock-live block) live
                         changed t)))))))

(defun loans-of (sources own inner)
  "The loans that SOURCES come to, as OWN and INNER have what each local holds."
  (let ((set 0))
    (dolist (source sources set)
      (setf set (logior set
                        (if (loan-p source)
                            (ash 1 (loan-index source))
                            (let ((n (local-number (car source))))
                              (ecase (cdr source)
                                (:own (aref own n))
                                (:inner (aref inner n))))))))))

(defun rooted-at (local)
  "The loans of LOCAL, or of a part of it."
  (let ((set 0))
    (loop for loan across *bloans*
          do (when (eq (loan-root loan) local)
               (setf set (logior set (ash 1 (loan-index loan))))))
    set))

(defun surely-same-leg-p (a b)
  "Are the legs A and B the same step from the same place, for certain? (Of
two elements of an array, or of a slice, only the running program can say.)"
  (and (eq (leg-kind a) (leg-kind b))
       (ecase (leg-kind a)
         (:deref t)
         (:field (string= (field-name (leg-what a)) (field-name (leg-what b))))
         (:tuple (eql (leg-what a) (leg-what b)))
         (:variant (equal (leg-what a) (leg-what b)))
         (:payload (eq (leg-what a) (leg-what b)))
         (:element (and (integerp (leg-what a)) (eql (leg-what a) (leg-what b))))
         (:index nil))))

(defun written-over (local legs)
  "The loans that are no more once the place at the end of LEGS from LOCAL
has been given a new value: those of that place, of what it is a part of, and
of what is in it or behind it. `walker.at = walker.at.next.as_mut().unwrap();`
puts in `walker.at` a reference to what `walker.at` referred to: and that is
lent to nothing that can be come to any more, since the reference that it was
lent through is not there. (rustc ends such a loan where the place is
assigned to, and only where the two are the same place for certain, or one a
part of the other: a loan of `rows[i].first` is not ended by a new value for
`rows[j]`. A loan that is of concern still, and that the new value would
leave nothing of, was an error where the place was written to: see
PLACES-MEET-P.)"
  (let ((set 0))
    (loop for loan across *bloans*
          do (when (and (eq (loan-root loan) local)
                        (loop for a in (loan-legs loan)
                              for b in legs
                              always (surely-same-leg-p a b)))
               (setf set (logior set (ash 1 (loan-index loan))))))
    set))

(defun after-event (event own inner)
  "What each local holds once EVENT has happened: OWN and INNER are changed."
  (flet ((no-more (gone)
           (dotimes (i (length own))
             (setf (aref own i) (logandc2 (aref own i) gone)
                   (aref inner i) (logandc2 (aref inner i) gone)))))
    (case (car event)
      (:def
       (destructuring-bind (local own-sources inner-sources fresh) (cdr event)
         (declare (ignore fresh))
         (let ((new-own (loans-of own-sources own inner))
               (new-inner (loans-of inner-sources own inner))
               (n (local-number local)))
           ;; what was lent of the variable is lent of what it was, and that
           ;; is no more
           (let ((gone (rooted-at local)))
             (unless (zerop gone)
               (setf new-own (logandc2 new-own gone)
                     new-inner (logandc2 new-inner gone))
               (no-more gone)))
           (setf (aref own n) new-own
                 (aref inner n) new-inner))))
      (:over
       ;; (what is put there comes after, in an :ADD: and holds none of them)
       (let ((gone (written-over (second event) (third event))))
         (unless (zerop gone) (no-more gone))))
      (:add
       (destructuring-bind (local sources) (cdr event)
         (let ((n (local-number local)))
           (setf (aref inner n) (logior (aref inner n) (loans-of sources own inner)))))))))

(defun work-out-holders (blocks)
  "What each local holds where each block begins."
  (let* ((count (hash-table-count *blocals*))
         (entry (first blocks))
         (work (list entry)))
    (setf (bblock-own entry) (make-array count :initial-element 0)
          (bblock-inner entry) (make-array count :initial-element 0))
    (loop while work
          do (let* ((block (pop work))
                    (own (copy-seq (bblock-own block)))
                    (inner (copy-seq (bblock-inner block))))
               (loop for event across (bblock-events block)
                     do (after-event event own inner))
               (dolist (next (bblock-next block))
                 (cond ((null (bblock-own next))
                        (setf (bblock-own next) (copy-seq own)
                              (bblock-inner next) (copy-seq inner))
                        (push next work))
                       (t
                        (let ((grew nil))
                          (dotimes (i count)
                            (let ((o (logior (aref (bblock-own next) i) (aref own i)))
                                  (n (logior (aref (bblock-inner next) i) (aref inner i))))
                              (unless (and (= o (aref (bblock-own next) i))
                                           (= n (aref (bblock-inner next) i)))
                                (setf (aref (bblock-own next) i) o
                                      (aref (bblock-inner next) i) n
                                      grew t))))
                          (when grew (pushnew next work))))))))))

;;; ------------------------------------------------------------------
;;; Where a loan and a use meet

(defun legs-meet (a b)
  "Are the legs A and B the same step from the same place? => :SAME; :APART
if they lead to different parts of it; NIL if that cannot be told."
  (and (eq (leg-kind a) (leg-kind b))
       (ecase (leg-kind a)
         (:deref :same)
         (:field (if (string= (field-name (leg-what a)) (field-name (leg-what b))) :same :apart))
         (:tuple (if (eql (leg-what a) (leg-what b)) :same :apart))
         ;; one element of an array is not told from another
         (:index :same)
         (:variant (if (equal (leg-what a) (leg-what b)) :same :apart))
         (:payload (if (eq (leg-what a) (leg-what b)) :same :apart))
         ;; (what a slice pattern names one by one is apart from what its
         ;; `rest @ ..` takes, as from each other)
         (:element (if (and (or (integerp (leg-what a)) (integerp (leg-what b)))
                            (not (eql (leg-what a) (leg-what b))))
                       :apart
                       :same)))))

(defun places-meet-p (lent used deep)
  "Does a use of the place at the end of the legs USED touch what is lent,
the place at the end of LENT from the same local? DEEP: the use is of all
that is there, and of what its pointers point at; else it is of the place
alone, as where a variable is given a new value."
  (loop
    (cond ((null lent) (return t))      ; what is used is what is lent, or a part of it
          ((null used)
           ;; what is used is what the loan is of a part of. Giving a
           ;; reference a new value leaves what it referred to alone; giving
           ;; a Box one drops what it held
           (return (or deep (notany #'reference-leg-p lent))))
          (t (case (legs-meet (pop lent) (pop used))
               (:same)
               (t (return nil)))))))

(defun clashes-p (kind loan)
  "Does a use of KIND clash with LOAN, where both are of the same place?
What is only to be lent to be written to (see RESERVE) can be read still;
and what is lent to be read can be said to be lent so later."
  (ecase kind
    ((:read :shared) (and (loan-mut loan) (not (loan-reserved loan))))
    (:reserve (loan-mut loan))
    ((:mut :write :move :update :activate :unique) t)))

(defun same-legs-p (a b)
  (and (= (length a) (length b))
       (every (lambda (x y) (eq (legs-meet x y) :same)) a b)))

(defun loans-in-scope (live own inner)
  "The loans held by a local that is still to be used."
  (let ((set 0))
    (loop for n from 0
          while (plusp live)
          do (when (logbitp 0 live)
               (setf set (logior set (aref own n) (aref inner n))))
             (setf live (ash live -1)))
    set))

(defun clashing-loan (event live own inner &optional (reach 0))
  "The loan that the use EVENT clashes with, if there is one: the first made.
The loans that it can clash with are those held by a local that is still to
be used, and those in REACH: see WORK-OUT-REACH."
  (destructuring-bind (root legs kind site spot) (cdr event)
    (declare (ignore site spot))
    (let ((scope (logior (loans-in-scope live own inner) reach)))
      (unless (zerop scope)
        (loop for loan across *bloans*
              do (when (and (logbitp (loan-index loan) scope)
                            (eq (loan-root loan) root)
                            (clashes-p kind loan)
                            (places-meet-p (loan-legs loan) legs
                                           (or (not (member kind '(:write :update)))
                                               ;; (the reading is of all that is there)
                                               (and (eq kind :update) (loan-mut loan)))))
                   (return loan)))))))

(defun later-use (loan block at own inner)
  "The first use of a local that holds LOAN, after the event numbered AT of
BLOCK: (site . how). What holds it there is followed, as far as it is given
to something else in the same block."
  (let ((holders 0)
        (bit (ash 1 (loan-index loan)))
        ;; (the block that it starts in can be come to again, round a loop:
        ;; and the use be before where it started)
        (seen '()))
    (dotimes (n (length own))
      (when (or (logtest bit (aref own n)) (logtest bit (aref inner n)))
        (setf holders (logior holders (ash 1 n)))))
    (labels ((scan (block from holders)
               (let ((events (bblock-events block)))
                 (loop for i from from below (length events)
                       for event = (aref events i)
                       do (case (car event)
                            (:use (when (logbitp (local-number (second event)) holders)
                                    (return-from later-use (cons (third event) (fourth event)))))
                            (:return (when (logbitp (local-number (second event)) holders)
                                       (return-from later-use (list (third event)))))
                            (:def (let ((n (local-number (second event))))
                                    ;; (what it held before, it holds no more)
                                    (setf holders
                                          (if (cl:some (lambda (source)
                                                         (and (consp source)
                                                              (logbitp (local-number (car source))
                                                                       holders)))
                                                       (append (third event) (fourth event)))
                                              (logior holders (ash 1 n))
                                              (logandc2 holders (ash 1 n))))))
                            ;; (and nothing holds it, once it is no more)
                            (:over (when (logtest bit (written-over (second event) (third event)))
                                     (setf holders 0))))))
               (dolist (next (bblock-next block))
                 (unless (member next seen)
                   (push next seen)
                   (scan next 0 holders)))))
      (scan block (1+ at) holders)
      nil)))

;;; ------------------------------------------------------------------
;;; Errors

(defun spot-text (spot)
  "The place SPOT as rustc writes it in a message, in quotes: `value` if it
has no name."
  (let ((text (and (spot-place spot) (describe-place (spot-place spot)))))
    (if text (format nil "`~A`" text) "value")))

(defun note-at (text node)
  "TEXT, as a note about where NODE is written."
  (let ((loc (and node (expr-start node))))
    (if loc (list text (car loc) (cdr loc)) (list text))))

(defun later-note (noun later &optional again)
  "The note about LATER, where what was lent is used after: see LATER-USE.
AGAIN: what was lent was lent the last time round a loop, by the code that
would lend it now. rustc points at the name of a method that it is handed
to."
  (let* ((site (car later))
         (how (cdr later))
         (text (cond ((eq how :stored) (format nil "~A later stored here" noun))
                     (again (format nil "~A used ~:[here~;by call~], in later iteration of loop"
                                    noun (eq how :call)))
                     (t (format nil "~A later ~A" noun
                                (case how
                                  (:call "used by call")
                                  (:captured "captured here by closure")
                                  (t "used here"))))))
         (name (and (eq how :call) (eq (car site) :method-call) (node-loc site))))
    (if name
        (list text (car name) (1+ (cdr name)))
        (note-at text site))))

(defun capture-notes (capture text)
  "What is said of a place that a closure borrowed or took, beside what is
said of the closure: TEXT, at the expression in its body that it did so for;
and, where another expression is why it asked for as much as it did, that."
  (let ((use (capture-use capture)) (why (capture-why capture)))
    (append (list (note-at text use))
            (and why (not (eq why use))
                 (list (note-at (format nil "capture is ~A because of use here"
                                        (ecase (capture-mode capture)
                                          (:shared "immutable")
                                          ((:mut :unique) "mutable")
                                          (:value "moved")))
                                why))))))

(defun borrow-error (event loan later &optional blame)
  "The error that the use EVENT is, LOAN being what it clashes with. LATER
is where what holds the loan is used after, as LATER-USE has it; or, if
nothing that holds it is, BLAME is the expression that hands it back: it is
lent for as long as the caller keeps it. The words are rustc's."
  (destructuring-bind (root legs kind site spot) (cdr event)
    (declare (ignore root legs))
    (let* ((used (spot-text spot))
           (lent (spot-text (loan-spot loan)))
           ;; a closure is what uses the place, or what it was lent to
           (taking (spot-capture spot))
           (taken (spot-capture (loan-spot loan)))
           (alone (and taken (eq (capture-mode taken) :unique)))
           (loc (expr-start site))
           (code nil) (message nil) (label nil) (first nil) (noun "borrow")
           (due "first borrow occurs due to use of ~A in closure"))
      (case kind
        (:update (setf kind (if (and (loan-mut loan) (not (loan-reserved loan))) :read :write)))
        ((:reserve :activate) (setf kind :mut)))
      (ecase kind
        (:unique
         (setf noun "first borrow")
         (cond (alone
                (setf code "E0524"
                      message (format nil "two closures require unique access to ~A at the same time"
                                      used)
                      label "second closure is constructed here"
                      first "first closure is constructed here"))
               (t
                (setf code "E0500"
                      message (format nil "closure requires unique access to ~A but it is already ~
                                           borrowed"
                                      used)
                      label "closure construction occurs here"
                      first "borrow occurs here"))))
        ((:mut :shared)
         (cond (alone
                (setf code "E0501"
                      message (format nil "cannot borrow ~A as ~:[immutable~;mutable~] because ~
                                           previous closure requires unique access"
                                      used (eq kind :mut))
                      label "second borrow occurs here"
                      first "closure construction occurs here"
                      noun "first borrow"))
               ((eq kind :shared)
                (setf code "E0502"
                      message (format nil "cannot borrow ~A as immutable because it is also ~
                                           borrowed as mutable"
                                      used)
                      label "immutable borrow occurs here"
                      first "mutable borrow occurs here"
                      noun "mutable borrow"))
               ((loan-mut loan)
                (setf code "E0499"
                      message (format nil "cannot borrow ~A as mutable more than once at a time" used)
                      label "second mutable borrow occurs here"
                      first "first mutable borrow occurs here"
                      noun "first borrow"))
               (t
                (setf code "E0502"
                      message (format nil "cannot borrow ~A as mutable because it is also borrowed ~
                                           as immutable"
                                      used)
                      label "mutable borrow occurs here"
                      first "immutable borrow occurs here"
                      noun "immutable borrow"))))
        (:read
         (setf code "E0503"
               message (format nil "cannot use ~A because it was mutably borrowed" used)
               label (format nil "use of borrowed ~A" lent)
               first (format nil "~A is borrowed here" lent)
               due "borrow occurs due to use of ~A in closure")
         ;; (what a closure copies into itself, rustc says is used where the
         ;; body names it)
         (when taking (setf loc (expr-start (capture-use taking)))))
        (:write
         (setf code "E0506"
               message (format nil "cannot assign to ~A because it is borrowed" used)
               label (format nil "~A is assigned to here but it was already borrowed" used)
               first (format nil "~A is borrowed here" used)
               due "borrow occurs due to use in closure"))
        (:move
         (setf code "E0505"
               message (format nil "cannot move out of ~A because it is borrowed" used)
               label (format nil "move out of ~A occurs here" used)
               first (format nil "borrow of ~A occurs here" lent)
               due "borrow occurs due to use in closure")))
      (let ((notes (append (list (note-at first (loan-site loan)))
                           (and taken (capture-notes taken (format nil due lent)))
                           (and taking
                                (case kind
                                  ((:mut :shared :unique)
                                   (capture-notes taking
                                                  (format nil "second borrow occurs due to use of ~A ~
                                                               in closure"
                                                          used)))
                                  (:move
                                   (capture-notes taking "move occurs due to use in closure")))))))
        ;; (of what is moved while a `&` or a call has it lent, rustc says
        ;; where the variable is declared)
        (when (and (eq kind :move) (not taken)
                   (not (eq (car (loan-site loan)) :p-bind)))
          (let ((binder (and (var-p (second event)) (gethash (second event) *bbinders*))))
            (when binder
              (setf notes (append (place-note (format nil "binding `~A` declared here"
                                                      (var-name (second event)))
                                              (node-loc binder))
                                  notes)))))
        (let ((again (and (eq (loan-site loan) site) (string= code "E0499"))))
          (when again
            ;; the loan is this one, as it was made the last time round
            (setf label (format nil "~A was mutably borrowed here in the previous iteration of the loop"
                                lent)
                  notes (and taking
                             (list (note-at (format nil "borrows occur due to use of ~A in closure"
                                                    used)
                                            (capture-use taking))))))
          (when (and later (car later))
            (push (later-note noun later again) notes)))
        (when blame
          (if (kept-until blame)
              (setf notes (append (kept-notes lent blame) notes))
              (push (note-at (format nil "returning this value requires that ~A stays borrowed" lent)
                             blame)
                    notes)))
        (loc-error loc message
                       :code code :label label
                       :notes (sort-notes (nreverse notes)))))))

(defun sort-notes (notes)
  "NOTES, those about a place in the text first, in the order of their places."
  (let ((placed (remove-if-not #'cdr notes))
        (plain (remove-if #'cdr notes)))
    (append (stable-sort placed (lambda (a b)
                                  (or (< (second a) (second b))
                                      (and (= (second a) (second b)) (< (third a) (third b))))))
            plain)))

(defun place-note (text place)
  "TEXT, as a note about PLACE, a (line . col): NIL if there is none."
  (and place (list (list text (car place) (cdr place)))))

(defun gone-error (loan event later &optional kept)
  "The error that LOAN is, of a local that goes at EVENT while it is lent
still. KEPT: the call that keeps what holds the loan, for as long as the
program may run or until a scope is over (see GIVEN-TO-A-THREAD). The words
are rustc's."
  (destructuring-bind (local end way) (cdr event)
    (declare (ignore way))
    (let* ((capture (spot-capture (loan-spot loan)))
           (lost (btemp-p local))
           (site (loan-site loan))
           ;; (of what a closure borrowed, rustc points at where its body names
           ;; it; and of a value in no variable, at the value: not at the `&`
           ;; before it)
           (loc (expr-start (cond (capture (capture-use capture))
                                  ((and lost (eq (car site) :ref)) (third site))
                                  (t site))))
           (text (spot-text (loan-spot loan)))
           ;; (rustc does not say where the variable is declared, of what a
           ;; pattern borrowed)
           (binder (and (not lost)
                        (not (eq (car (loan-site loan)) :p-bind))
                        (gethash local *bbinders*)))
           (notes (append
                   (and binder
                        (place-note (format nil "binding `~A` declared here" (var-name local))
                                    (node-loc binder)))
                   (and capture (list (note-at "value captured here" (loan-site loan))))
                   (and kept (kept-notes text kept))
                   (place-note (if lost
                                   "temporary value is freed at the end of this statement"
                                   (format nil "~A dropped here while still borrowed" text))
                               (and end (node-end end)))
                   (and later (car later)
                        (list (later-note "borrow" later))))))
      (loc-error loc
                     (if lost
                         "temporary value dropped while borrowed"
                         (format nil "~A does not live long enough" text))
                     :code (if lost "E0716" "E0597")
                     :label (if lost
                                "creates a temporary value which is freed while still in use"
                                "borrowed value does not live long enough")
                     :notes (sort-notes notes)))))

(defun handed-back-error (loan blame)
  "The error that LOAN is, of something of the body's own that what the body
hands back holds: BLAME is the expression that rustc says hands it back. It
is a reference to that thing if it is the very expression that lends it, and
a value that refers to it otherwise."
  (let* ((site (loan-site loan))
         (root (loan-root loan))
         (place (spot-place (loan-spot loan)))
         (text (and (var-p root) place (describe-place place)))
         (same (and (eq site blame) (eq (car site) :ref)))
         (what (cond ((null text) "temporary value")
                     ((place-legs place) (format nil "local data `~A`" text))
                     ((member root *bparams*) (format nil "function parameter `~A`" text))
                     (t (format nil "local variable `~A`" text))))
         (loc (expr-start blame)))
    (loc-error loc
                   (format nil "cannot return ~:[value referencing~;reference to~] ~A" same what)
                   :code "E0515"
                   :label (format nil "returns a ~:[value referencing~;reference to~] data owned by ~
                                       the current function"
                                  same)
                   :notes (unless same
                            (list (note-at (if text
                                               (format nil "`~A` is borrowed here" text)
                                               "temporary value created here")
                                           site))))))

(defun nodes-down-to (from target)
  "The nodes of the tree FROM that TARGET is inside, the outermost first: NIL
if it is not inside FROM."
  (labels ((walk (tree above)
             (cond ((eq tree target) (return-from nodes-down-to (reverse above)))
                   ((consp tree)
                    (let ((above (if (keywordp (car tree)) (cons tree above) above)))
                      (loop for tail on tree
                            while (consp tail)
                            do (walk (car tail) above)))))))
    (walk from '())
    nil))

;;; ------------------------------------------------------------------
;;; What a thread is given

(defun for-good-p (blame)
  "Is BLAME, which keeps a loan in being (see RETURNED-LOANS), a call that
keeps what it is given for as long as the program may run?"
  (and blame (info blame :kept-for-good)))

(defun kept-loan-p (loan blame)
  "Is LOAN kept for good by BLAME, a call, and to be spoken of as a loan of
what does not last so long? It is not where what the call is given is a
closure that borrowed what was lent: rustc speaks of the closure then."
  (or (loan-for-good loan)
      (and (kept-until blame) (not (spot-capture (loan-spot loan))))))

(defun outer-variable-p (local)
  "Is LOCAL a variable of the code around the closure whose body is gone over?"
  (let ((depth (and *bclosure* (info *bclosure* :depth))))
    (and depth (var-p local) (< (var-depth local) depth))))

(defun closure-outlived-error (closure blame)
  "The error that the call BLAME, in the body of CLOSURE, keeps for good a
reference to what CLOSURE has only while it runs. The words are rustc's."
  (let ((loc (expr-start blame)))
    (loc-error loc "lifetime may not live long enough"
                   :label "argument requires that `'1` must outlive `'static`"
                   :notes (list (note-at "lifetime `'1` represents this closure's body" closure)))))

(defun lent-on-for-good (closure capture spot held)
  "A thread that the body of CLOSURE starts may keep, for as long as the
program runs, a loan of a variable of the code around CLOSURE: the body has
said so, as (root legs blame) for each such loan and the call that keeps it.
Then CLOSURE has to have that for as long. CAPTURE is what CLOSURE takes of
the place SPOT, and HELD is what it holds for that. If it borrowed the place,
the loan is kept for good by the same call. And if it took the place to keep,
or to write to, then the body could lend it only while it runs: an error."
  (loop for (root legs blame) in (info closure :lent-for-good)
        do (when (and (eq root (capture-root capture))
                      (way-within-p (spot-legs spot) legs))
             ;; (there is such a loan only where it borrowed the place)
             (let ((loan (find-if (lambda (source)
                                    (and (loan-p source) (eq (loan-spot source) spot)))
                                  (car held))))
               (when (and loan (null (loan-for-good loan)))
                 (setf (loan-for-good loan) blame)))
             ;; (once for each such loan: but what is said twice of one place
             ;; is said once, see REPORT-MOVE-ERRORS)
             (unless (eq (capture-mode capture) :shared)
               (push (closure-outlived-error closure blame) (car *bfound*))))))

(defun thread-faults (ty want &optional early)
  "Why a value of the type TY cannot be sent to another thread, if WANT is
:SEND, or shared with one, if it is :SYNC: (text . what) for each type in it
that Rust will not let a thread have, once each, in the order they are come
to; TEXT is the type as rustc writes it, and WHAT is :SEND or :SYNC, which of
the two it is not. NIL if a thread may have it, and where that cannot be
told: of a type parameter, a trait object, a closure in a variable. EARLY:
rustc says this before it has settled what the number literals are that no
code gives a type, and writes such a type as `{integer}`."
  (let ((found '()) (seen '()))
    (labels ((fault (text what)
               (pushnew (cons text what) found :test #'equal))
             (walk (ty want)
               (let ((ty (prune ty)))
                 (unless (or (atom ty) (member (cons ty want) seen :test #'equal))
                   (push (cons ty want) seen)
                   (case (car ty)
                     ;; a `&T` is sent by sharing the T; a `&mut T`, by sending it
                     (:ref (walk (third ty) (if (second ty) want :sync)))
                     ;; (what a raw pointer is to, nobody sees to)
                     (:ptr (fault (type-string ty) want))
                     ((:box :vec :option :array :slice) (walk (second ty) want))
                     (:result (walk (second ty) want) (walk (third ty) want))
                     (:tuple (dolist (part (cdr ty)) (walk part want)))
                     (:adt (let* ((adt (adt-of ty))
                                  (name (if (eq want :send) "Send" "Sync"))
                                  (definition (and adt (adt-definition ty)))
                                  (promise (and definition
                                                (assoc name (adt-promised definition) :test #'equal))))
                             (cond
                               ;; (`unsafe impl Send`: what is in it is not asked)
                               (promise
                                (loop for arg in (cddr ty)
                                      for asked in (rest promise)
                                      do (dolist (each asked) (walk arg each))))
                               (adt
                                (dolist (field (adt-fields adt))
                                  (walk (field-type field) want))
                                (dolist (variant (adt-variants adt))
                                  (dolist (field (variant-fields variant))
                                    (walk (field-type field) want)))))))
                     (:std
                      (let ((inner (third ty))
                            (*unsettled-literals* early))
                        (case (second ty)
                          ;; counts that are not kept in step
                          ((rc weak) (fault (type-string ty) want))
                          ;; (what rustc finds in a Ref or a RefMut: a pointer
                          ;; to what was lent, and the RefCell's count)
                          ((cell-ref cell-mut)
                           (fault (format nil "NonNull<~A>" (type-string inner)) want)
                           (fault "Cell<isize>" :sync))
                          ;; (a pointer that is there to be shared)
                          (atomic-ptr nil)
                          ((ref-cell cell unsafe-cell)
                           (if (eq want :sync)
                               (fault (type-string ty) :sync)
                               (walk inner :send)))
                          ;; a lock is given back by the thread that took it
                          ((mutex-guard rw-read-guard rw-write-guard)
                           (if (eq want :send)
                               (fault (type-string ty) :send)
                               (walk inner :sync)))
                          ;; what an Arc holds is shared, and may be dropped anywhere
                          ((arc sync-weak) (walk inner :sync) (walk inner :send))
                          (mutex (walk inner :send))
                          ((rw-lock once-lock lazy-lock)
                           (walk inner :send)
                           (when (eq want :sync) (walk inner :sync)))
                          ;; (one thread's own: nothing keeps two from filling it at once)
                          ((once-cell lazy-cell)
                           (if (eq want :sync)
                               (fault (type-string ty) :sync)
                               (walk inner :send)))
                          (receiver
                           (if (eq want :sync)
                               (fault (type-string ty) :sync)
                               (walk inner :send)))
                          ((sender sync-sender) (walk inner :send))
                          ((join-handle scoped-join-handle) nil)
                          ;; (a key, and each thread has its own of what it is to)
                          (local-key nil)
                          (t (dolist (part (cddr ty)) (walk part want)))))))))))
      (walk (if early ty (resolve ty)) want))
    (nreverse found)))

(defun closure-faults (closure)
  "Why the closure CLOSURE, which has been gone over, cannot be given to
another thread: as THREAD-FAULTS has it, of all that the closure takes. What
it takes to keep is sent there; what it borrows is shared, and what it borrows
to write to is as good as sent."
  (let ((found '()))
    (loop for (mode . ty) in (info closure :taken)
          do (dolist (fault (thread-faults ty (if (eq mode :shared) :sync :send)))
               (pushnew fault found :test #'equal)))
    (nreverse found)))

(defun thread-fault-error (loc text what &rest notes)
  "The error that a thread cannot be given, or cannot hand back, a value of
the type that rustc writes as TEXT: it is not `Send`, if WHAT is :SEND, or
not `Sync`. LOC is where rustc says so, (line . col). The words are rustc's."
  (let ((said (format nil "`~A` cannot be ~:[sent~;shared~] between threads safely"
                      text (eq what :sync))))
    (loc-error loc said
                   :code "E0277"
                   :label said
                   :notes (cons (list (format nil "help: the trait `~:[Send~;Sync~]` is not ~
                                                   implemented for `~A`"
                                              (eq what :sync) text))
                                (mapcar #'list notes)))))

(defun thread-closure (arg)
  "The closure that ARG is, which a thread is to be started with: one that is
written there, or the one that a `let` put in the variable that ARG names.
NIL if that cannot be told."
  (case (car arg)
    (:closure arg)
    (:path (cdr (assoc (info arg :var) (car *bclosures*))))))

(defun note-thread-faults (node arg closure)
  "The call NODE starts a thread with ARG, which is the closure CLOSURE:
note the errors that are of what CLOSURE takes, and of what it hands back,
that Rust will not let a thread have. rustc speaks of what comes back where
the function is named, and of what is taken where ARG is; and it says the
same thing of what is taken once in a function, where it first comes to it."
  (let* ((made (prune (ty-of arg)))
         (result (and (eq (type-head made) :fn) (third made))))
    ;; (which it does as soon as it has seen the call)
    (loop for (text . what) in (and result (thread-faults result :send t))
          do (push (thread-fault-error (if (eq (car node) :method-call)
                                           ;; (the name, after its dot)
                                           (let ((dot (node-loc node)))
                                             (cons (car dot) (1+ (cdr dot))))
                                           (expr-start (second node)))
                                       text what)
                   (car *bfaults*)))
    (loop for (text . what) in (closure-faults closure)
          do (let ((error (thread-fault-error
                           (expr-start arg) text what
                           "required because it's used within this closure")))
               (unless (find (compile-error-message error) (cdr *bfaults*)
                             :key #'compile-error-message :test #'string=)
                 (push error (cdr *bfaults*)))))))

(defun given-to-a-thread (node args temps)
  "NODE is a call with ARGS, whose values wait in TEMPS. If it is of a
function of the library that starts a thread with what it is given, that has
to be safe to give a thread, and what the thread hands back to be safe to
hand back: a closure that can be told is looked at (see THREAD-CLOSURE), and
what is wrong is an error of the types, in rustc's words. And `thread::spawn`
keeps what it is given for as long as the program may run: what that holds is
lent for good, which is noted as it is of what the body hands back, (:return
temp node nil), with NODE marked. A thread of a scope keeps what it is given
until the scope is over, which is not before the body has been left that
starts it: that is noted in the same way, and NODE marked as such a call. So
what the thread borrowed is lent for the rest of the body, and is nothing
that goes when the body is left; and it may be anything of the code around a
closure, which is what a scope is for."
  (let* ((callee (or (info node :fsig) (info node :callee)))
         (keeps (and (fsig-p callee) (fsig-keeps callee))))
    (when (member keeps '(:scope :static))
      (dolist (arg args)
        (let ((closure (thread-closure arg)))
          (when closure
            (note-thread-faults node arg closure))))
      (if (eq keeps :static)
          (setf (info node :kept-for-good) t)
          (setf (info node :kept-for-scope) (or (scope-binder node) t)))
      (dolist (temp temps)
        (when temp (note :return temp node nil))))))

(defun scope-binder (node)
  "NODE is `s.spawn(..)`, `s` being the scope that a thread is started in. If
`s` is what the closure was given whose body this is, with no type written for
it, the pattern that declares it: rustc then writes the lifetime of the scope
as `'1`, and says of that pattern what the type of `s` is."
  (let* ((recv (and (eq (car node) :method-call) (second node)))
         (var (and recv (eq (car recv) :path) (info recv :var)))
         (binder (and var (gethash var *bbinders*))))
    (and *bclosure* binder
         (member var *bparams*)
         (let ((param (find binder (second *bclosure*) :key #'first)))
           (and param (null (second param))))
         binder)))

(defun kept-until (blame)
  "How long BLAME keeps what it is given, as rustc writes that lifetime, if
BLAME is a call that keeps it (see GIVEN-TO-A-THREAD): `'static`; or `'1`, of
a thread of a scope that the closure being gone over was given. T where it
keeps it for a time that has no name here; NIL of any other expression."
  (cond ((null blame) nil)
        ((info blame :kept-for-good) "'static")
        ((consp (info blame :kept-for-scope)) "'1")
        ((info blame :kept-for-scope) t)))

(defun kept-notes (text blame)
  "The notes that TEXT is lent for as long as the call BLAME keeps it: where
rustc has a name for how long that is."
  (let ((until (kept-until blame)))
    (and (stringp until)
         (cons (note-at (format nil "argument requires that ~A is borrowed for `~A`" text until)
                        blame)
               (scope-notes blame)))))

(defun scope-notes (blame)
  "The note about the scope that BLAME starts a thread in, if it is such a
call: where it is declared, and what its type is."
  (let ((binder (info blame :kept-for-scope)))
    (and (consp binder)
         (list (note-at "has type `&'1 Scope<'1, '_>`" binder)))))

(defun escape-route (returned closure)
  "A closure that borrowed something of the body's own is in what the body
hands back: RETURNED is the expression that hands it back. How does rustc
take that? => (values how at). :RETURNED, the closure is handed back, by the
expression AT; :ARGUMENT, it is handed to the call AT, whose value is what
is handed back: of both rustc says that the closure may outlive the function.
:KEPT, it was put somewhere first, and rustc says only that what it borrowed
does not live for long enough.

It is the first of these wherever the type that the function hands back is
written out, since the closure then has to be made into that: a `Box<dyn
Fn()>`, say. Where the type is an `impl Trait`, or has one in it, it hangs
on the last thing done with the closure before it is handed back, and what
is here is what rustc was seen to do."
  (flet ((call-p (node)
           (case (car node)
             (:method-call t)
             (:call (and (member (info node :call) '(:fn :funcall)) t))))
         (made-p (node)
           (case (car node)
             (:struct-lit t)
             (:call (and (member (info node :call) '(:some :ok :err :variant :struct)) t)))))
    (cond ((kept-until returned) (values :argument returned))
          ((or (null *bimpl*) (eq returned closure)) (values :returned returned))
          (t (let* ((above (nodes-down-to returned closure))
                    (call (if above
                              (find-if #'call-p above)
                              (and (call-p returned) returned))))
               (cond ((and call (eq *bimpl* :bound)) (values :returned returned))
                     (call (values :argument call))
                     ((and above (notany #'made-p above)) (values :returned returned))
                     (t (values :kept nil))))))))

(defun escaping-capture-error (loan blame event)
  "The error that LOAN is, of something of the body's own that a closure
borrowed, where the closure is in what the body hands back: BLAME is the
expression that hands it back, and EVENT where what was lent goes. The words
are rustc's."
  (let* ((capture (spot-capture (loan-spot loan)))
         (closure (capture-closure capture))
         (text (spot-text (loan-spot loan))))
    (multiple-value-bind (how at) (escape-route blame closure)
      (if (eq how :kept)
          (gone-error loan event nil)
          (let ((loc (expr-start closure)))
            (loc-error loc
                           (format nil "~:[closure~;async block~] may outlive the current function, ~
                                        but it borrows ~A, which is owned by the current function"
                                   (info closure :async) text)
                           :code "E0373"
                           :label (format nil "may outlive borrowed value ~A" text)
                           :notes (append
                                   (sort-notes
                                    (list* (note-at (format nil "~A is borrowed here" text)
                                                    (capture-use capture))
                                           (let ((until (or (kept-until at) "'static")))
                                             (cond ((eq how :returned)
                                                    (list (note-at "closure is returned here" at)))
                                                   ((stringp until)
                                                    (cons (note-at (format nil "function requires argument ~
                                                                                type to outlive `~A`"
                                                                           until)
                                                                   at)
                                                          (scope-notes at)))))))
                                   (list (list (format nil "help: to force the closure to take ~
                                                            ownership of ~A (and any other referenced ~
                                                            variables), use the `move` keyword"
                                                       text))))))))))

(defun returned-loans (blocks)
  "A vector: for each loan, the expression that rustc says hands it back, if
what the body hands back somewhere holds it; NIL if nothing that is handed
back does. Such a loan lasts for longer than the body is in, and so, to
rustc, it is of concern wherever the code can get to from where it is made,
whether or not anything that holds it is still to be used. (Of the places
that hand it back, rustc speaks of the first.)"
  (let ((returned (make-array (length *bloans*) :initial-element nil)))
    ;; (what a thread keeps that a closure of the body starts: see LENT-ON-FOR-GOOD)
    (loop for loan across *bloans*
          do (setf (aref returned (loan-index loan)) (loan-for-good loan)))
    (when *bkind*
      (dolist (block blocks)
        (let ((own (copy-seq (bblock-own block)))
              (inner (copy-seq (bblock-inner block))))
          (loop for event across (bblock-events block)
                do (when (eq (car event) :return)
                     (destructuring-bind (temp node blames) (cdr event)
                       (let* ((n (local-number temp))
                              (set (logior (aref own n) (aref inner n))))
                         (unless (zerop set)
                           (let ((blame (or (loop for blame in blames
                                                    thereis (blame-node blame))
                                            node)))
                             (loop for loan across *bloans*
                                   do (when (and (logbitp (loan-index loan) set)
                                                 (null (aref returned (loan-index loan))))
                                        (setf (aref returned (loan-index loan)) blame))))))))
                   (after-event event own inner)))))
    returned))

(defun direct-loans (sources)
  "The loans among SOURCES, as a set: those that are made there and then."
  (let ((set 0))
    (dolist (source sources set)
      (when (loan-p source)
        (setf set (logior set (ash 1 (loan-index source))))))))

(defun reach-after (event reach wanted)
  "REACH, once EVENT has happened: see WORK-OUT-REACH."
  (case (car event)
    (:def (destructuring-bind (local own inner fresh) (cdr event)
            (declare (ignore fresh))
            (logior (logandc2 reach (rooted-at local))
                    (logand wanted (logior (direct-loans own) (direct-loans inner))))))
    (:add (logior reach (logand wanted (direct-loans (third event)))))
    (:over (logandc2 reach (written-over (second event) (third event))))
    (:gone (logandc2 reach (rooted-at (second event))))
    (t reach)))

(defun work-out-reach (blocks wanted)
  "A vector: for each block, by its number, the loans in WANTED, a set, that
are lent still where it begins, whether or not anything that holds them is
still to be used there. WANTED are the loans that are handed back (see
RETURNED-LOANS): such a one is lent for as long as the caller likes, and so
it is lent wherever the code can get to from where it was made, until what it
is a loan of goes, or is given another value. (rustc cannot tell the ways on
that hand it back from those that do not.)"
  (let ((reach (make-array (length *bblocks*) :initial-element nil))
        (work (list (first blocks))))
    (setf (aref reach (bblock-index (first blocks))) 0)
    (loop while work
          do (let* ((block (pop work))
                    (set (aref reach (bblock-index block))))
               (loop for event across (bblock-events block)
                     do (setf set (reach-after event set wanted)))
               (dolist (next (bblock-next block))
                 (let ((had (aref reach (bblock-index next))))
                   (cond ((null had)
                          (setf (aref reach (bblock-index next)) set)
                          (push next work))
                         ((/= had (logior had set))
                          (setf (aref reach (bblock-index next)) (logior had set))
                          (pushnew next work)))))))
    reach))

(defun outliving-loans (event live own inner returned reach)
  "The loans of the local that goes at EVENT which are of concern still
there, as a set: those that a local which is still to be used holds, and
those that are handed back (see RETURNED-LOANS) and are in REACH: see
WORK-OUT-REACH. A loan of what a reference of the local's refers to is not
one of the local."
  (let ((local (second event))
        (alive (loans-in-scope live own inner))
        (set 0))
    (loop for loan across *bloans*
          for i = (loan-index loan)
          do (when (and (eq (loan-root loan) local)
                        (notany #'reference-leg-p (loan-legs loan))
                        (if (aref returned i)
                            ;; (of a value in no variable that is handed back,
                            ;; see HANDED-BACK-ERRORS)
                            (and (var-p local) (logbitp i reach))
                            (logbitp i alive)))
               (setf set (logior set (ash 1 i)))))
    set))

(defun block-places (blocks)
  "A vector: for each block, by its number, where it comes in the order that
rustc goes over the blocks in. A block comes before the blocks that it leads
to, and of those the one that was linked to first comes before the others:
but what several of them lead to comes after them all. (That is reverse
postorder, and how rustc gets it: go as deep as can be along the last way out
of each block, note a block when all its ways out have been tried, and read
the notes backwards. So the ways out of a block are linked here in the order
that rustc has them in.)"
  (let ((seen (make-array (length *bblocks*) :initial-element nil))
        (places (make-array (length *bblocks*) :initial-element 0))
        (done '())
        (count 0))
    (labels ((visit (block)
               (unless (aref seen (bblock-index block))
                 (setf (aref seen (bblock-index block)) t)
                 ;; (the latest link is the first in the list)
                 (dolist (next (bblock-next block)) (visit next))
                 (push block done))))
      (visit (first blocks)))
    (dolist (block done places)
      (setf (aref places (bblock-index block)) (incf count)))))

(defun scope-errors (ends returned places)
  "The errors that ENDS come to: each is (event loans block at own inner),
a place where a local goes while the loans LOANS of it are of concern still.
rustc says one thing of each local, however many ways out of its block there
are on which it goes while it is lent: of the way out that it comes to first
(see BLOCK-PLACES), and there of the loan that was made first. And it lays
out the going of a local once for all the `return`s that the code leaves its
block by, and once for all the `break`s out of the same loop: what is lent on
the way to any of them is lent there."
  (let ((locals '()) (errors '()) (said 0))
    (dolist (end ends)
      (pushnew (second (first end)) locals))
    (dolist (local (nreverse locals) (values (nreverse errors) said))
      (let ((ways '()))                 ; (way place end ...), for each way out
        (dolist (end ends)
          (destructuring-bind (event loans block &rest state) end
            (declare (ignore loans state))
            (when (eq (second event) local)
              (let ((place (aref places (bblock-index block)))
                    (way (assoc (fourth event) ways :test #'equal)))
                (cond (way
                       (setf (second way) (max (second way) place))
                       (push end (cddr way)))
                      (t (push (list (fourth event) place end) ways)))))))
        (let* ((first (first (sort ways #'< :key #'second)))
               (all (reduce #'logior (cddr first) :key #'second))
               (loan (find-if (lambda (loan) (logbitp (loan-index loan) all)) *bloans*))
               (end (find-if (lambda (end) (logbitp (loan-index loan) (second end)))
                             (reverse (cddr first))))
               (blame (aref returned (loan-index loan))))
          (setf said (logior said (ash 1 (loan-index loan))))
          (destructuring-bind (event loans block at own inner) end
            (declare (ignore loans))
            (push (cond ((kept-loan-p loan blame) (gone-error loan event nil blame))
                        ((and blame (spot-capture (loan-spot loan)))
                         (escaping-capture-error loan blame event))
                        ((and blame (not *bopaque*)) (handed-back-error loan blame))
                        (blame (gone-error loan event nil))
                        (t (gone-error loan event (later-use loan block at own inner))))
                  errors)))))))

(defun handed-back-errors (returned unwound)
  "The errors that the loans in RETURNED are (see RETURNED-LOANS) which
rustc speaks of one by one: those of what does not go until the body has been
left, or is not said to -- a parameter, a value in no variable -- and those
in UNWOUND, a set, which are lent still where the body could be left by
unwinding: see UNWINDS-P. (UNWOUND has none but loans of the body's own
variables: one of the code around a closure does not go when the closure has
run.)"
  (loop for loan across *bloans*
        for i = (loan-index loan)
        for blame = (aref returned i)
        for root = (loan-root loan)
        when (and blame (notany #'reference-leg-p (loan-legs loan)))
          append (cond ((not (var-p root))
                        (and (btemp-p root) (btemp-lost root) (not *bopaque*)
                             (list (if (kept-until blame)
                                       (gone-error loan (list :gone root nil nil) nil blame)
                                       (handed-back-error loan blame)))))
                       ((outer-variable-p root)
                        ;; it does not go here: but the closure that this is
                        ;; the body of has it for no longer than it is lent it
                        (when (for-good-p blame)
                          (push (list root (loan-legs loan) blame)
                                (info *bclosure* :lent-for-good)))
                        nil)
                       ((member root *bparams*)
                        (list (cond ((kept-loan-p loan blame)
                                     (gone-error loan (list :gone root *bbody* :return) nil blame))
                                    ((spot-capture (loan-spot loan))
                                     (escaping-capture-error loan blame
                                                             (list :gone root *bbody* :return)))
                                    (*bopaque*
                                     (gone-error loan (list :gone root *bbody* :return) nil))
                                    (t (handed-back-error loan blame)))))
                       ((and (logbitp i unwound) (not *bopaque*))
                        (list (cond ((kept-loan-p loan blame)
                                     (gone-error loan (list :gone root *bbody* :return) nil blame))
                                    ((spot-capture (loan-spot loan))
                                     (escaping-capture-error loan blame
                                                             (list :gone root *bbody* :return)))
                                    (t (handed-back-error loan blame))))))))

(defun find-clashes (blocks)
  "The errors in the body that has been laid out, in the order they are come to."
  (let* ((errors '())
         (ends '())
         (returned (returned-loans blocks))
         (wanted (let ((set 0))
                   (loop for loan across *bloans*
                         do (when (aref returned (loan-index loan))
                              (setf set (logior set (ash 1 (loan-index loan))))))
                   set))
         (reaches (and (plusp wanted) (work-out-reach blocks wanted)))
         (unwound 0)
         (mine 0)                       ; the loans of the variables that go in this body
         ;; the places that could not be said to be lent later (see RESERVE):
         ;; rustc says nothing of lending one, when the time for that comes
         (spoiled '()))
    (dolist (block blocks)
      (let* ((events (bblock-events block))
             (n (length events))
             (lives (make-array (1+ n))))
        ;; the locals still to be used before each event
        (setf (aref lives n) (live-after-block block))
        (loop for i from (1- n) downto 0
              do (setf (aref lives i) (live-before (aref events i) (aref lives (1+ i)))))
        (let ((own (copy-seq (bblock-own block)))
              (inner (copy-seq (bblock-inner block)))
              (reach (if reaches (aref reaches (bblock-index block)) 0)))
          (dotimes (i n)
            (let ((event (aref events i)))
              (case (car event)
                (:access
                 (let ((loan (and (not (and (eq (fourth event) :activate)
                                            (loop for (root . legs) in spoiled
                                                    thereis (and (eq root (second event))
                                                                 (same-legs-p legs (third event))))))
                                  (clashing-loan event (aref lives i) own inner reach))))
                   (when (and loan (eq (fourth event) :reserve))
                     (push (cons (second event) (third event)) spoiled))
                   (when loan
                     ;; what holds it is used later; or nothing is, and it is
                     ;; lent still because it is handed back
                     (let* ((held (logbitp (loan-index loan)
                                           (loans-in-scope (aref lives i) own inner)))
                            (n (local-number (second event)))
                            ;; what is used holds the loan itself (see
                            ;; FLOW-STORES): to rustc that is where it is
                            ;; used later, and it need look no further
                            (itself (logbitp (loan-index loan)
                                             (logior (aref own n) (aref inner n)))))
                       (push (borrow-error event loan
                                           (cond ((not held) nil)
                                                 (itself (list (fifth event)))
                                                 (t (later-use loan block i own inner)))
                                           (and (not held) (aref returned (loan-index loan))))
                             errors)))))
                (:gone
                 ;; (a variable of the body's own, since it goes)
                 (setf mine (logior mine (rooted-at (second event))))
                 (let ((loans (outliving-loans event (aref lives (1+ i)) own inner returned reach)))
                   (unless (zerop loans)
                     (push (list event loans block i (copy-seq own) (copy-seq inner)) ends))))
                (:unwind (setf unwound (logior unwound reach))))
              (after-event event own inner)
              (setf reach (reach-after event reach wanted)))))))
    (multiple-value-bind (gone said) (scope-errors (nreverse ends) returned (block-places blocks))
      (append (nreverse errors)
              gone
              (handed-back-errors returned (logand mine (logandc2 unwound said)))))))

;;; ------------------------------------------------------------------
;;; Entry points

(defun locals-in-events ()
  "The locals that the body which has been laid out does something with."
  (let ((found '()))
    (loop for block across *bblocks*
          do (map nil (lambda (event) (pushnew (second event) found))
                  (bblock-events block)))
    found))

(defun accesses-in-events ()
  "The events of the body which has been laid out that are uses of places:
those of each block in the order they happen."
  (let ((found '()))
    (loop for block across *bblocks*
          do (let ((events (bblock-events block)))
               (map nil (lambda (event)
                          (when (eq (car event) :access) (push event found)))
                    ;; (the latest first, until the blocks are settled)
                    (if (listp events) (reverse events) events))))
    (nreverse found)))

(defun impl-in (syn)
  "Is there a type that is not written out, an `impl Trait`, in the type
that SYN is the syntax of? => NIL; :BOUND, if one says a lifetime, as `impl
Fn() + 'a` does; T otherwise."
  (let ((found nil))
    (labels ((walk (tree)
               (when (consp tree)
                 (when (and (eq (car tree) :t-dyn) (third tree))
                   (setf found (if (or (eq found :bound) (lifetimes-of tree)) :bound t)))
                 (loop for tail on tree
                       while (consp tail)
                       do (walk (car tail))))))
      (walk syn))
    found))

(defun check-borrows-in (thunk &key params kind opaque impl global body closure)
  "Call THUNK, which lays out a body; then say what is wrong in it. PARAMS is
(variable . pattern) for each of the body's parameters that is a variable;
KIND, OPAQUE, IMPL, GLOBAL and BODY are what *BKIND*, *BOPAQUE*, *BIMPL*,
*BGLOBAL* and *BBODY* are to be. CLOSURE: the closure that the body is the
body of, in a body that is being gone over: what is wrong in it is said with
what is wrong in that. => (values locals accesses): the locals that the body
does something with, and its events that are uses of places; and, of a
body that is no closure's, whether what is wrong in it is its types."
  (let ((*bfaults* (if closure *bfaults* (cons nil nil)))
        (*bfound* (if closure *bfound* (list nil)))
        (*bclosure* closure)
        (*bclosures* (if closure *bclosures* (list nil)))
        (*bblocks* (make-array 16 :adjustable t :fill-pointer 0))
        (*blocals* (make-hash-table :test 'eq))
        (*bloans* (make-array 8 :adjustable t :fill-pointer 0))
        (*bloops* '())
        (*bscopes* '())
        (*bparams* (mapcar #'car params))
        (*btemps* (list nil))
        (*bbinders* (make-hash-table :test 'eq))
        (*bkind* kind)
        (*bopaque* opaque)
        (*bimpl* impl)
        (*bglobal* global)
        (*bbody* body)
        (*bback* nil)
        (*bthis* nil)
        (*bblock* nil))
    (loop for (var . pat) in params
          do (declared var pat))
    (setf *bblock* (fresh-block))
    (funcall thunk)
    (when (plusp (fill-pointer *bloans*))
      (settle-blocks)
      (let ((blocks (reached-blocks)))
        (work-out-liveness blocks)
        (work-out-holders blocks)
        (setf (car *bfound*) (append (reverse (find-clashes blocks)) (car *bfound*)))))
    (unless closure
      (keep-move-errors (or (car *bfaults*) (cdr *bfaults*) (car *bfound*))))
    (values (locals-in-events)
            (accesses-in-events)
            (and (not closure) (or (car *bfaults*) (cdr *bfaults*)) t))))

(defun check-borrows (body &key params ret ret-syn opaque global)
  "Go over BODY, the body of a function whose types have been worked out, or
what a constant or a static is. PARAMS is (variable . pattern) for each of
the function's parameters that is a variable, and RET the type of what it
hands back, written as RET-SYN; OPAQUE, that it is written as an `impl
Trait`; GLOBAL, that BODY is not a function's. => true if what is wrong in
BODY is its types: a thread in it is given what Rust will not let it have
(see GIVEN-TO-A-THREAD). rustc goes over neither the borrows nor the moves of
such a body, and nothing else is to be said of it."
  (let ((*lifetime-memo* (or *lifetime-memo* (make-hash-table :test 'equal)))
        (ret (and ret (prune ret))))
    (nth-value 2 (check-borrows-in (lambda () (lower-with (handed-back body) body))
                                   :params params
                                   :kind (and (not global) (return-kind ret))
                                   ;; (an iterator over references says a lifetime)
                                   :opaque (and opaque
                                                (not (and (eq (type-head ret) :iter)
                                                          (holds-p (second ret)))))
                                   :impl (impl-in ret-syn)
                                   :global global
                                   :body body))))

(defun check-shared-static (item gvar)
  "ITEM declares the static GVAR. A static is every thread's to borrow, so
its type has to be one that is safe to share: what in it is not, is an error
in rustc's words, where the type is written. (A `static mut` is for `unsafe`
code alone to touch, and nothing is asked of it.)"
  (unless (gvar-mutable gvar)
    (let ((loc (or (node-loc (getf (cdr item) :type)) (node-loc item))))
      (keep-move-errors
       (loop for (text . what) in (thread-faults (gvar-type gvar) :sync)
             collect (thread-fault-error
                      loc text what
                      "shared static variables must have a type that implements `Sync`"))))))
