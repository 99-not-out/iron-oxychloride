;;;; rt-async.lisp -- `async`: a function that stops where it waits, and goes on
;;;;
;;;; The compiler writes the body of an `async` block as it writes that of a
;;;; closure, with an (AWAIT ...) in it for each `.await`, and puts it in an
;;;; ASYNC-LAMBDA. That is a macro, and what is here is how it cuts the body
;;;; (docs/adr/0041): with each form of the body goes what is to be done with
;;;; its value, and what comes after an AWAIT is then a function, which the
;;;; future keeps until it is polled again.
;;;;
;;;; SBCL's walker expands the macros of the body first, so there are only the
;;;; special forms of Lisp to know, and the few of SBCL's own that its macros
;;;; write. A form with no AWAIT in it stays as it is. One that has one is cut,
;;;; and with it every form that it is in.

(in-package :clrust.runtime)

;;; ------------------------------------------------------------------
;;; The future that an `async` block is

(defstruct (async-block (:constructor make-async-block (body release kind))
                        (:conc-name task-) (:copier nil))
  (body nil :type (or function null))   ; which is given the future; NIL once it has begun
  (release nil :type (or function null)) ; what drops what the block took, where that is anything
  (kind nil :type cons)                 ; the type of what it gives, which is the compiler's
                                        ; to read; and does it work with any floats?
  (next nil :type (or function null))   ; where it goes on, if it waits
  (context nil)                         ; what it is being polled with
  (value nil)
  (state :new :type (member :new :waits :done :broken))
  ;; what is to be done for the scopes that it is in, the innermost first
  (cleanups '() :type list))

(defun async-block-gives (task)
  "The type of what TASK gives, as the compiler writes it."
  (car (task-kind task)))

(defun leave-scopes (task count)
  "Do what is to be done at the end of the COUNT innermost scopes of TASK."
  (loop repeat count do (funcall (the function (pop (task-cleanups task)))))
  nil)

(defun task-let-go (task)
  "TASK goes no further: drop what it holds, and then what it took."
  (setf (task-next task) nil (task-body task) nil)
  (unwind-protect (loop while (task-cleanups task) do (leave-scopes task 1))
    ;; (what is dropped may panic: the rest goes all the same)
    (if (task-cleanups task)
        (task-let-go task)
        (let ((release (shiftf (task-release task) nil)))
          (when release (funcall release)))))
  nil)

(defun task-go-on (task)
  (let ((next (shiftf (task-next task) nil)))
    (if next
        (funcall next)
        (funcall (the function (shiftf (task-body task) nil)) task))))

(defun async-block-resume (task waker)
  "Poll TASK with WAKER. True if it is done: ASYNC-BLOCK-TAKE is what it gave."
  (case (task-state task)
    (:done (panic "`async fn` resumed after completion"))
    (:broken (panic "`async fn` resumed after panicking")))
  (setf (task-context task) waker)
  (let ((whole nil))
    (unwind-protect
         (progn (if (cdr (task-kind task))
                    (with-rust-floats (task-go-on task))
                    (task-go-on task))
                (setf whole t))
      (unless whole
        (setf (task-state task) :broken)
        (task-let-go task))))
  (when (eq (task-state task) :done)
    (when (task-release task) (task-let-go task))
    t))

(defun async-block-take (task)
  "What TASK, which is done, gave."
  (shiftf (task-value task) nil))

(setf (get 'async-block 'dropped-by) #'task-let-go)

;;; ------------------------------------------------------------------
;;; What the compiler writes in the body of one

(defun wait-until (ready value)
  "In an ASYNC-LAMBDA: stop here until READY is true, which is worked out again
each time the future is polled, and go on with VALUE. See CUT-WAIT."
  (declare (ignore ready value))
  (error "WAIT-UNTIL is a form of ASYNC-LAMBDA's, and is no function."))

(defmacro await (future task)
  "`FUTURE.await` in TASK, where FUTURE is a variable that has an `async` block."
  `(wait-until (async-block-resume ,future (task-context ,task)) (async-block-take ,future)))

(defmacro await-poll (poll reader)
  "`FUTURE.await`, where POLL is the form that polls it, for a `Poll<T>`, and
READER reads what a `Ready` has in it."
  (let ((polled (gensym "POLLED")))
    `(let ((,polled :pending))
       (wait-until (not (eq (setq ,polled ,poll) :pending)) (,reader ,polled)))))

(defmacro async-lambda ((task) &body body &environment env)
  "The function that the body of an `async` block is, for MAKE-ASYNC-BLOCK."
  `(lambda (,task)
     (declare (type async-block ,task) (ignorable ,task))
     ,(cut-body task `(progn ,@body) env)))

;;; ------------------------------------------------------------------
;;; The cutting
;;;
;;; CUT is given a form and its SEQUEL: what is to be done with its value, and
;;; gives a form that does the one and then the other. A SEQUEL is a function
;;; from a form to a form; or it is the name of a local function, where more than
;;; one form is to go on with it, as the two sides of an IF are.

(defvar *task* nil "The variable that has the future whose body is being cut.")

(defvar *waiting-forms* nil "Form -> whether there is a wait in it.")
(defvar *ways-out* nil "Form -> the blocks and the tags around it that it may leave for.")

(defvar *scopes-deep* 0
  "How many scopes the form being cut is in that have something to be done at
their end.")

(defstruct (sequel (:constructor make-sequel (then)) (:constructor make-joined-sequel (name &optional values)))
  then                                  ; a function: form -> form
  name                                  ; or the name of a local one
  values)                               ; which takes as many values as there are

(defmacro and-then ((value) &body body)
  "The SEQUEL that BODY makes of the form VALUE."
  `(make-sequel (lambda (,value) ,@body)))

(defun give (sequel form)
  "FORM, and then SEQUEL with its value."
  (cond ((sequel-then sequel) (funcall (sequel-then sequel) form))
        ((sequel-values sequel) `(multiple-value-call #',(sequel-name sequel) ,form))
        (t `(,(sequel-name sequel) ,form))))

(defun cannot-cut (what)
  (error "clrust cannot compile an `async` block with ~A in it." what))

(defun cut-body (task form env)
  "FORM, the body of the `async` block TASK, cut where it waits."
  (let ((*task* task)
        (*scopes-deep* 0)
        (*waiting-forms* (make-hash-table :test #'eq))
        (*ways-out* (make-hash-table :test #'eq)))
    (all-cut (cut (sb-walker:macroexpand-all form env)
                  '()
                  (and-then (value)
                    `(setf (task-value ,task) ,value (task-state ,task) :done))))))

(defun all-cut (form)
  "FORM, which is to have no wait in it any more: one that CUT did not come to
is in a place that it knows nothing of."
  (labels ((look (form around)
             (cond ((or (atom form) (eq (car form) 'quote)))
                   ((eq (car form) 'wait-until)
                    (cannot-cut (format nil "an `.await` in a ~S" around)))
                   (t (loop for tail = form then (cdr tail)
                            while (consp tail)
                            do (look (car tail) (if (consp (car form)) around (car form))))))))
    (look form nil)
    form))

;;; --- what there is in a form

(defun made-function-p (form)
  "Is FORM one that nothing in it is done by, when it is come to?"
  (and (consp form) (member (car form) '(quote function lambda load-time-value)) t))

(defun binding-values (bindings)
  (loop for binding in bindings when (consp binding) append (rest binding)))

(defun called-lambda (form)
  "FORM is (MULTIPLE-VALUE-CALL #'(LAMBDA ...) form), which is what a
MULTIPLE-VALUE-BIND is, and is how SBCL goes through a vector: that LAMBDA. NIL
if what it calls is not written there."
  (let ((function (second form)))
    (and (consp function) (eq (car function) 'function)
         (consp (second function)) (eq (car (second function)) 'lambda)
         (second function))))

(defun waits-p (form)
  "Is there a wait in FORM? One in a function that is made there is none."
  (if (or (atom form) (made-function-p form))
      nil
      (multiple-value-bind (waits known) (gethash form *waiting-forms*)
        (if known
            waits
            (setf (gethash form *waiting-forms*)
                  (flet ((any (forms) (and (find-if #'waits-p forms) t)))
                    (case (car form)
                      (wait-until t)
                      (declare nil)
                      (multiple-value-call
                       (or (any (cddr (called-lambda form))) (any (cddr form))))
                      ((flet labels block return-from the truly-the sb-kernel:the* sb-c::with-source-form)
                       (any (cddr form)))
                      ((let let*) (or (any (binding-values (second form))) (any (cddr form))))
                      (t (any (rest form))))))))))

(defun ways-out (form)
  "Where FORM may leave for: (:BLOCK name) for each block that is around it, and
(:TAG name) for each tag. One that a function made in it leaves for is one."
  (if (or (atom form) (member (car form) '(quote declare load-time-value)))
      '()
      (multiple-value-bind (ways known) (gethash form *ways-out*)
        (if known
            ways
            (setf (gethash form *ways-out*) (ways-out-of form))))))

(defun ways-out-of (form)
  (flet ((all (forms)
           (let ((ways '()))
             (dolist (form forms ways)
               (setf ways (union (ways-out form) ways :test #'equal))))))
    (case (car form)
      (function (and (consp (second form)) (all (rest (second form)))))
      (lambda (all (cddr form)))
      ((flet labels) (all (append (loop for (nil nil . body) in (second form) append body)
                                  (cddr form))))
      ((let let*) (all (append (binding-values (second form)) (cddr form))))
      (block (remove (list :block (second form)) (all (cddr form)) :test #'equal))
      (return-from (adjoin (list :block (second form)) (all (cddr form)) :test #'equal))
      ((the truly-the sb-kernel:the* sb-c::with-source-form) (all (remove-if-not #'consp (cddr form))))
      (go (list (list :tag (second form))))
      (tagbody (let ((tags (remove-if #'consp (rest form))))
                 (remove-if (lambda (way) (and (eq (first way) :tag) (member (second way) tags)))
                            (all (remove-if-not #'consp (rest form))))))
      (t (all (remove-if-not #'consp (rest form)))))))

(defun constant-p (form)
  "Is FORM the same whenever it is worked out?"
  (if (symbolp form)
      (or (keywordp form) (member form '(nil t)))
      (or (atom form) (made-function-p form))))

(defun declarations-and-body (forms)
  "=> (values declarations forms): what is said of a variable holds for a closure
too, but that a value is no longer wanted afterwards does not."
  (let ((declarations (loop while (and (consp (first forms)) (eq (car (first forms)) 'declare))
                            collect (pop forms))))
    (values (loop for (nil . said) in declarations
                  for kept = (remove 'dynamic-extent said :key #'first)
                  when kept collect `(declare ,@kept))
            forms)))

(defun said-of (variable declarations)
  "What DECLARATIONS say of VARIABLE, as a declaration of its own."
  (let ((said (loop for (nil . specifiers) in declarations
                    append (loop for (kind . more) in specifiers
                                 when (and (eq kind 'type) (member variable (rest more)))
                                   collect `(type ,(first more) ,variable)
                                 when (and (member kind '(ignore ignorable)) (member variable more))
                                   collect `(ignorable ,variable)))))
    (and said `((declare ,@said)))))

;;; --- the ways out of what is cut
;;;
;;; AROUND is what the form is in that is cut too: an alist from a way out, as
;;; WAYS-OUT has them, to the SEQUEL that is gone on with there, and how many
;;; scopes that is in.

(defun leave-form (depth then)
  "THEN, which is in DEPTH scopes, after what is to be done to get there."
  (if (= depth *scopes-deep*)
      then
      `(progn (leave-scopes ,*task* ,(- *scopes-deep* depth)) ,then)))

(defun go-out (way value around)
  "Leave by WAY with VALUE, a variable or a constant."
  (destructuring-bind (sequel . depth) (cdr (assoc way around :test #'equal))
    (leave-form depth (give sequel value))))

(defun cut-around (form ways around sequel)
  "FORM has no wait in it, and may leave by WAYS for what is cut. It is done
where there is a block or a tag for each of them, and then it is seen how it
was left."
  (let* ((stay (gensym "STAY")) (left (gensym "LEFT")) (value (gensym "VALUE"))
         (inner `(return-from ,stay ,form)))
    (loop for (kind name) in ways
          for i from 1
          do (setf inner (if (eq kind :block)
                             `(let ((,value (block ,name ,inner)))
                                (setq ,left ,i)
                                (return-from ,stay ,value))
                             `(progn (tagbody ,inner ,name)
                                     (setq ,left ,i)
                                     (return-from ,stay nil)))))
    `(let* ((,left 0) (,value (block ,stay ,inner)))
       (declare (type fixnum ,left) (ignorable ,value))
       (case ,left
         (0 ,(give sequel value))
         ,@(loop for way in ways
                 for i from 1
                 collect `(,i ,(go-out way value around)))))))

;;; --- the forms, each in its turn

(defun cut (form around sequel)
  "FORM, and then SEQUEL with its value: see above."
  (if (waits-p form)
      (cut-waiting form around sequel)
      (let ((ways (remove-if-not (lambda (way) (assoc way around :test #'equal)) (ways-out form))))
        (cond ((null ways) (give sequel form))
              ((and (member (car form) '(return-from go)) (null (rest ways)))
               (cut-waiting form around sequel))
              (t (cut-around form ways around sequel))))))

(defun joined (sequel make)
  "The form that MAKE gives of a SEQUEL that it may use more than once."
  (if (sequel-name sequel)
      (funcall make sequel)
      (let ((name (gensym "SEQUEL")) (value (gensym "VALUE")))
        `(flet ((,name (,value) (declare (ignorable ,value)) ,(give sequel value)))
           ,(funcall make (make-joined-sequel name))))))

(defun cut-forms (forms around sequel)
  "FORMS, one after the other, and then SEQUEL with the value of the last."
  (cond ((null forms) (give sequel nil))
        ((null (rest forms)) (cut (first forms) around sequel))
        (t (cut (first forms) around
                (and-then (value)
                  `(progn ,@(and (consp value) (list value))
                          ,(cut-forms (rest forms) around sequel)))))))

(defun cut-arguments (forms around make)
  "What MAKE gives of forms for the values of FORMS, which are worked out in
their order. One before a wait is kept in a variable."
  (labels ((next (forms done)
             (if (null forms)
                 (funcall make (reverse done))
                 (let ((later (find-if (lambda (form) (cut-p form around)) (rest forms))))
                   (cut (first forms) around
                        (and-then (value)
                          (if (and later (not (constant-p value)))
                              (let ((kept (gensym "KEPT")))
                                `(let ((,kept ,value)) ,(next (rest forms) (cons kept done))))
                              (next (rest forms) (cons value done)))))))))
    (next forms '())))

(defun cut-p (form around)
  (or (waits-p form)
      (find-if (lambda (way) (assoc way around :test #'equal)) (ways-out form))))

(defun cut-wait (ready value sequel)
  "(WAIT-UNTIL READY VALUE)"
  (let ((again (gensym "AGAIN")))
    `(labels ((,again ()
                (cond (,ready ,(give sequel value))
                      (t (setf (task-state ,*task*) :waits
                               (task-next ,*task*) #',again)
                         nil))))
       (,again))))

(defun cut-waiting (form around sequel)
  "CUT, for a FORM that there is a wait in."
  (destructuring-bind (operator . more) form
    (case operator
      (wait-until (cut-wait (first more) (second more) sequel))
      (progn (cut-forms more around sequel))
      (locally (cut-forms (nth-value 1 (declarations-and-body more)) around sequel))
      ((macrolet symbol-macrolet)       ; (which have been expanded)
       (cut-forms (nth-value 1 (declarations-and-body (rest more))) around sequel))
      ;; (what SBCL's SETF writes around what it makes: the place, as it was
      ;; written, which nothing is done with, and the form)
      (sb-c::with-source-form (cut (second more) around sequel))
      ((the truly-the sb-kernel:the*)
       (cut (second more) around
            (if (and (consp (first more)) (eq (car (first more)) 'values))
                sequel
                (and-then (value) (give sequel `(,operator ,(first more) ,value))))))
      (setq (cut-setq more around sequel))
      (if (destructuring-bind (test then &optional else) more
            (joined sequel
                    (lambda (sequel)
                      (cut test around
                           (and-then (value)
                             `(if ,value ,(cut then around sequel) ,(cut else around sequel))))))))
      (let (if (told-p (first more))
               (cut-told (first more) (second more) around sequel)
               (cut-let (first more) (rest more) around sequel)))
      (told-call (cut-told-call (first more) (second more) around sequel))
      (let* (cut-let* (first more) (rest more) around sequel))
      (block (joined sequel
                     (lambda (sequel)
                       (cut-forms (rest more)
                                  (acons (list :block (first more)) (cons sequel *scopes-deep*) around)
                                  sequel))))
      (return-from
       (cut (second more) around
            (and-then (value)
              (let ((kept (gensym "VALUE")))
                `(let ((,kept ,value))
                   (declare (ignorable ,kept))
                   ,(go-out (list :block (first more)) kept around))))))
      (go (go-out (list :tag (first more)) nil around))
      (tagbody (cut-tagbody more around sequel))
      (unwind-protect (cut-unwind-protect (first more) (rest more) around sequel))
      ((flet labels) (cut-functions operator (first more) (rest more) around sequel))
      (multiple-value-call (cut-values-call (called-lambda form) (rest more) around sequel))
      (multiple-value-prog1
          (cut (first more) around
               (and-then (value)
                 (let ((kept (gensym "VALUE")))
                   `(let ((,kept ,value))
                      ,(cut-forms (rest more) around
                                  (and-then (value)
                                    `(progn ,@(and (consp value) (list value))
                                            ,(give sequel kept)))))))))
      ((catch progv throw eval-when) (cannot-cut (format nil "a ~A around an `.await`" operator)))
      (t (when (consp operator) (cannot-cut "a LAMBDA that is called around an `.await`"))
         (when (and (special-operator-p operator) (not (eq operator 'sb-c::%funcall)))
           (cannot-cut (format nil "a ~S around an `.await`" operator)))
         (cut-arguments more around
                        (lambda (arguments) (give sequel `(,operator ,@arguments))))))))

(defun cut-setq (pairs around sequel)
  (destructuring-bind (variable form &rest more) pairs
    (cut form around
         (and-then (value)
           (if more
               `(progn (setq ,variable ,value) ,(cut-setq more around sequel))
               (give sequel `(setq ,variable ,value)))))))

(defun told-p (bindings)
  "Is this what CALLING-FROM is: a call that is told where it is?"
  (and (null (rest bindings)) (eq (car (first bindings)) '*called-from*)))

(defun cut-told (bindings form around sequel)
  "(LET BINDINGS FORM), where FORM is a call, or has one in it that gives its
value. That call is what is told. What it is given is worked out before."
  (labels ((told (form)
             (case (and (consp form) (first form))
               ((let let* progn locally the truly-the)
                (append (butlast form) (list (told (first (last form))))))
               (unwind-protect `(unwind-protect ,(told (second form)) ,@(cddr form)))
               (t `(told-call ,bindings ,form)))))
    (cut (told form) around sequel)))

(defun cut-told-call (bindings call around sequel)
  (if (or (atom call) (special-operator-p (first call)))
      (cannot-cut (format nil "a ~S that is told where it is" (if (consp call) (first call) call)))
      (cut-arguments (rest call) around
                     (lambda (values)
                       (give sequel `(let ,bindings (,(first call) ,@values)))))))

(defun bound-pairs (bindings)
  "BINDINGS, each as (variable form), of variables that are lexical."
  (loop for binding in bindings
        for (variable form) = (if (consp binding) binding (list binding nil))
        do (when (eq (sb-int:info :variable :kind variable) :special)
             (cannot-cut (format nil "a binding of ~S around an `.await`" variable)))
        collect (list variable form)))

(defun cut-let (bindings forms around sequel)
  (multiple-value-bind (declarations body) (declarations-and-body forms)
    (let ((pairs (bound-pairs bindings)))
      (joined sequel
              (lambda (sequel)
                (cut-arguments (mapcar #'second pairs) around
                               (lambda (values)
                                 `(let ,(mapcar #'list (mapcar #'first pairs) values)
                                    ,@declarations
                                    ,(cut-forms body around sequel)))))))))

(defun cut-let* (bindings forms around sequel)
  (multiple-value-bind (declarations body) (declarations-and-body forms)
    (joined sequel
            (lambda (sequel)
              (labels ((next (pairs)
                         (if (null pairs)
                             (cut-forms body around sequel)
                             (destructuring-bind (variable form) (first pairs)
                               (cut form around
                                    (and-then (value)
                                      `(let ((,variable ,value))
                                         ,@(said-of variable declarations)
                                         ,(next (rest pairs)))))))))
                (next (bound-pairs bindings)))))))

(defun cut-tagbody (statements around sequel)
  "Each part of it, from one tag to the next, is a local function."
  (let* ((parts (let ((parts (list (list (gensym "START")))))
                  (dolist (statement statements)
                    (if (consp statement)
                        (push statement (rest (first parts)))
                        (push (list statement) parts)))
                  (loop for (tag . forms) in (reverse parts) collect (cons tag (reverse forms)))))
         (names (loop for (tag) in parts collect (gensym (format nil "AT-~A" tag)))))
    (joined sequel
            (lambda (sequel)
              (let ((around (append (loop for (tag) in parts
                                          for name in names
                                          collect (let ((name name))
                                                    (list* (list :tag tag)
                                                           (and-then (value)
                                                             (declare (ignore value))
                                                             `(,name))
                                                           *scopes-deep*)))
                                    around)))
                `(labels ,(loop for (nil . forms) in parts
                                for (name next) on names
                                collect `(,name ()
                                           ,(cut-forms
                                             forms around
                                             (let ((next next))
                                               (and-then (value)
                                                 `(progn ,@(and (consp value) (list value))
                                                         ,(if next `(,next) (give sequel nil))))))))
                   (,(first names))))))))

(defun cut-unwind-protect (form cleanup around sequel)
  "What is to be done at the end is put among the cleanups of the future, and
is done from there, however that end comes."
  (when (or (find-if #'waits-p cleanup) (sequel-values sequel))
    (cannot-cut "an `.await` in what is done at the end of a scope"))
  (let ((name (gensym "AT-THE-END")) (depth *scopes-deep*))
    `(flet ((,name () ,@cleanup))
       (push #',name (task-cleanups ,*task*))
       ,(let ((*scopes-deep* (1+ depth)))
          (cut form around
               (and-then (value)
                 (let ((kept (gensym "VALUE")) (*scopes-deep* depth))
                   `(let ((,kept ,value))
                      (leave-scopes ,*task* 1)
                      ,(give sequel kept)))))))))

(defun cut-functions (operator functions forms around sequel)
  "A FLET or a LABELS. What its functions do is not cut: none of them waits, or
leaves for what is."
  (dolist (function functions)
    (when (cut-p `(lambda ,@(rest function)) around)
      (cannot-cut "a local function that leaves what is around an `.await`")))
  (multiple-value-bind (declarations body) (declarations-and-body forms)
    (joined sequel
            (lambda (sequel)
              `(,operator ,functions ,@declarations ,(cut-forms body around sequel))))))

(defun cut-values-call (function forms around sequel)
  "A MULTIPLE-VALUE-CALL of FUNCTION, a LAMBDA, with the values of FORMS."
  (unless (and function (null (rest forms)))
    (cannot-cut "a MULTIPLE-VALUE-CALL of an `.await`"))
  (destructuring-bind (parameters . body) (rest function)
    (multiple-value-bind (declarations body) (declarations-and-body body)
      (joined sequel
              (lambda (sequel)
                (let ((name (gensym "VALUES")))
                  `(flet ((,name ,parameters ,@declarations ,(cut-forms body around sequel)))
                     ,(cut (first forms) around (make-joined-sequel name t)))))))))
