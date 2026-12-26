(in-package :clrust)

;;; What a signature says of lifetimes.
;;;
;;; The types that the checker works with have no lifetimes in them, and a
;;; program does the same whatever lifetimes are written in it. They are a
;;; promise to the borrow checker, and it is the syntax that is asked what
;;; was promised (see *LIFETIMES*, in the parser). Two things are worked out
;;; of a signature here, with no more than what is written in it.
;;;
;;; The one is where a lifetime had to be written and was not: E0106.
;;;
;;; The other is its FLOW: which of the things that a function is handed
;;; the thing that it hands back can hold what was lent of. `fn longer<'a>(a:
;;; &'a str, b: &'a str) -> &'a str` says both; `fn left<'a, 'b>(a: &'a str,
;;; b: &'b str) -> &'a str` says the first. That is told by names: of the
;;; lifetimes, and of the type parameters too, since what a `T` stands for
;;; may be a reference. Where a name is in a place that a function is lent
;;; to write to, as in `fn pin<'a>(board: &mut Vec<&'a str>, note: &'a str)`,
;;; what is there may be given what the others hold under that name.
;;;
;;; A value is taken to hold what its type has room for in two parts (see
;;; the borrow checker): what a reference was lent itself, and what there is
;;; in the rest of it. So a name stands for the one or for the other, and
;;; where the rest of a type has names that are not all asked for, nothing
;;; is said of it. That forgets what is lent: it never makes any of it up.

(defstruct (flow (:constructor make-flow (params ret outlives missing certain lenders)))
  params                                ; for each thing handed over, the receiver first: (top rest mut)
  ret                                   ; (reference-p top rest) of what is handed back; NIL if that is nothing
  outlives                              ; ((longer . shorter) ...), as declared: `'b: 'a` is ("'b" . "'a")
  missing                               ; where a lifetime of what is handed back is not written, and
                                        ; cannot be told: ((line . col) ...)
  certain                               ; rustc is sure to say so
  lenders)                              ; ((parameter . lifetimes) ...): what it could have been lent by

(defparameter *no-lifetime-types*
  '("Vec" "Option" "Result" "Box" "Rc" "Arc" "Weak" "String" "HashMap" "HashSet" "BTreeMap"
    "BTreeSet" "VecDeque" "BinaryHeap" "RefCell" "Cell" "Mutex" "RwLock" "PathBuf" "Path"
    "OsString" "OsStr" "Ordering" "Duration" "Instant" "File")
  "Types of the standard library that have no lifetime of their own: what a
value of one can hold, the types it is made with say.")

(defparameter *lifetime-types*
  '("Chars" "CharIndices" "SplitWhitespace" "Iter" "IterMut" "Keys" "Values" "ValuesMut" "Ref"
    "RefMut" "Drain" "Windows" "Chunks")
  "Types of the standard library that have a lifetime, which is not often
written: those of which there is none of the same name that has no lifetime,
as there is of `Lines`.")

(defun lifetime-name (name)
  (concatenate 'string "'" name))

(defun unwritten-lifetimes (name)
  "How many lifetimes the type called NAME has, which need not be written
where it is named: NIL if that is not known. => (values count sure): SURE if
it is known from the declaration."
  (let ((declared (gethash name *declared-lifetimes*)))
    (cond ((integerp declared) (values declared t))
          (declared nil)
          ((member name *primitive-type-names* :test #'string=) (values 0 t))
          ((member name *no-lifetime-types* :test #'string=) (values 0 t))
          ((member name *lifetime-types* :test #'string=) (values 1 nil))
          (t nil))))

(defun type-names (syn scope self-names elided &key output unnamed)
  "The names in the type SYN, as it is written, of what a value of it can
hold that was lent: its lifetimes, each as \"'a\", and its type parameters,
which SCOPE has the names of. SELF-NAMES are those of `Self`. ELIDED is
called for a lifetime that is not written, with where it would be and whether
that one is there is known for sure: it gives its name, or NIL. UNNAMED is
called for an `impl Trait`, which is a type parameter with no name, with the
names of the lifetimes that it is bound by, and gives it one; with OUTPUT,
the names of all the type parameters there are, an `impl Trait` is one that
is handed back, and can hold what any of those does.
=> (values names unsure written). UNSURE: a type is named of which it is
not known what lifetimes it has. WRITTEN: the lifetimes that are those of
SYN itself, and not of `Self`."
  (let ((names '()) (unsure nil) (written '()))
    (labels ((add (name)
               (when name (pushnew name names :test #'equal)))
             (lifetime (entry syn sure)
               ;; ENTRY: (name line . col) as it is written, or NIL
               (let ((name (if (and entry (string/= (car entry) "_"))
                               (lifetime-name (car entry))
                               (funcall elided (if entry (cdr entry) (node-loc syn)) sure))))
                 (when name
                   (pushnew name written :test #'equal)
                   (add name))))
             (walk (syn)
               (case (car syn)
                 (:t-ref
                  (lifetime (first (lifetimes-of syn)) syn t)
                  (walk (third syn)))
                 (:t-path
                  (destructuring-bind (segs args) (cdr syn)
                    (let ((name (car (last segs))))
                      (cond ((and (null (cdr segs)) (null args) (member name scope :test #'string=))
                             (add name))
                            ((and (null (cdr segs)) (string= name "Self"))
                             (mapc #'add self-names))
                            ((and (cdr segs) (member (first segs) (cons "Self" scope) :test #'string=))
                             ;; `T::Item`: what that is cannot be told here
                             (setf unsure t))
                            (t
                             (let ((given (lifetimes-of syn)))
                               (if given
                                   (dolist (entry given) (lifetime entry syn t))
                                   (multiple-value-bind (count sure) (unwritten-lifetimes name)
                                     (if count
                                         (dotimes (i count) (lifetime nil syn sure))
                                         (setf unsure t)))))
                             (mapc #'walk args))))))
                 (:t-binding (walk (third syn)))
                 (:t-tuple (mapc #'walk (second syn)))
                 ((:t-array :t-slice) (walk (second syn)))
                 (:t-dyn
                  (dolist (entry (lifetimes-of syn)) (lifetime entry syn t))
                  (dolist (bound (second syn))
                    ;; (the lifetimes in `Fn(&str) -> &str` are its own)
                    (when (eq (car bound) :t-path) (mapc #'walk (third bound))))
                  (when (third syn)
                    (cond (output (mapc #'add output))
                          (unnamed
                           (add (funcall unnamed
                                         (loop for entry in (lifetimes-of syn)
                                               unless (string= (car entry) "_")
                                                 collect (lifetime-name (car entry)))))))))
                 ((:t-qpath) (setf unsure t))
                 (t nil))))
      (walk syn))
    (values (nreverse names) unsure (nreverse written))))

(defun type-position (syn scope self-names elided &rest keys)
  "=> (values top rest unsure written reference-p). If the type SYN is a
reference as it is written, TOP is its lifetime and REST the names in what it
refers to; if not, TOP is NIL and REST the names in all of it. See
TYPE-NAMES."
  (if (eq (car syn) :t-ref)
      (let* ((entry (first (lifetimes-of syn)))
             (top (if (and entry (string/= (car entry) "_"))
                      (lifetime-name (car entry))
                      (funcall elided (if entry (cdr entry) (node-loc syn)) t))))
        (multiple-value-bind (rest unsure written)
            (apply #'type-names (third syn) scope self-names elided keys)
          (values top rest unsure
                  (if top (adjoin top written :test #'equal) written)
                  t)))
      (multiple-value-bind (rest unsure written)
          (apply #'type-names syn scope self-names elided keys)
        (values nil rest unsure written nil))))

(defun signature-flow (item)
  "What the signature of the fn ITEM says of what is lent: a FLOW."
  (let* ((plist (cdr item))
         (home (item-home item))
         (home-scope (and home
                          (mapcar #'first (getf (cdr home) (if (eq (car home) :impl) :generics :params)))))
         (scope (append (mapcar #'first (getf plist :generics)) home-scope))
         (anon 0)
         (unnamed '())
         (self (getf plist :self))
         (count 0) (only nil) (unsure nil)
         (params '()) (lenders '())
         ;; `F: 'a`: what an F holds was lent for as long as 'a is, at least
         (outlives (loop for (name . bounds) in (getf plist :outlives)
                         append (loop for bound in bounds
                                      collect (cons name (lifetime-name bound))))))
    (flet ((fresh (loc sure)
             (declare (ignore loc sure))
             (incf anon)))
      (let ((self-names (if (and home (eq (car home) :impl))
                            (type-names (getf (cdr home) :type) home-scope nil #'fresh)
                            (list "Self"))))
        ;; what the method is called on
        (when self
          (push (if (member self '(:ref :mut))
                    (list (let ((name (getf plist :self-lifetime)))
                            (if (and name (string/= name "_")) (lifetime-name name) (incf anon)))
                          self-names
                          (eq self :mut))
                    (list nil self-names nil))
                params))
        (dolist (param (getf plist :params))
          (destructuring-bind (pat syn) param
            (multiple-value-bind (top rest maybe written)
                (type-position syn scope self-names #'fresh
                               :unnamed (lambda (bounds)
                                          (let ((name (format nil "impl#~D" (incf anon))))
                                            (push name unnamed)
                                            (dolist (bound bounds)
                                              (push (cons name bound) outlives))
                                            name)))
              (when maybe (setf unsure t))
              ;; rustc counts the lifetimes of each parameter, and adds them up
              (incf count (length written))
              (when written
                (push (cons (if (eq (car pat) :p-bind) (second pat) "_") (length written)) lenders)
                (setf only (first written)))
              (push (list top rest (and (eq (car syn) :t-ref) (second syn) t)) params))))
        (let* ((params (nreverse params))
               ;; the lifetime that those which are not written in what is
               ;; handed back are: that of `&self`; or the only one there is
               (source (cond ((member self '(:ref :mut)) (first (first params)))
                             ((= count 1) only)))
               (missing '()) (all-sure t)
               (ret (let ((syn (getf plist :ret)))
                      (and syn
                           (multiple-value-bind (top rest maybe written reference-p)
                               (type-position syn scope self-names
                                              (lambda (loc sure)
                                                (or source
                                                    (progn (push loc missing)
                                                           (unless sure (setf all-sure nil))
                                                           nil)))
                                              :output (append scope unnamed))
                             (declare (ignore maybe written))
                             (list reference-p top rest))))))
          (make-flow params ret
                     (append (loop for (name . bounds) in (getf plist :lifetimes)
                                   append (loop for bound in bounds
                                                collect (cons (lifetime-name name)
                                                              (lifetime-name bound))))
                             outlives)
                     (nreverse missing)
                     (and missing all-sure
                          (not (member self '(:ref :mut)))
                          (or (>= count 2) (and (= count 0) (not unsure))))
                     (nreverse lenders)))))))

;;; ------------------------------------------------------------------
;;; E0106

(defun lenders-text (lenders)
  "The end of rustc's help for a lifetime that is not written: what the
reference could have been lent by."
  (flet ((one (lender)
           (if (= (cdr lender) 1)
               (format nil "`~A`" (car lender))
               (format nil "one of `~A`'s ~D lifetimes" (car lender) (cdr lender)))))
    (cond ((null lenders) "but there is no value for it to be borrowed from")
          ((and (null (cdr lenders)) (> (cdr (first lenders)) 1))
           (format nil "but the signature does not say which ~A it is borrowed from"
                   (one (first lenders))))
          ((null (cdr lenders)) nil)
          ((null (cddr lenders))
           (format nil "but the signature does not say whether it is borrowed from ~A or ~A"
                   (one (first lenders)) (one (second lenders))))
          (t (format nil "but the signature does not say whether it is borrowed from ~{~A, ~}or ~A"
                     (mapcar #'one (butlast lenders)) (one (car (last lenders))))))))

(defun missing-lifetime-error (locs &optional help)
  (compile-error (car (first locs)) (cdr (first locs))
                 (format nil "missing lifetime specifier~P" (length locs))
                 :code "E0106"
                 :label "expected named lifetime parameter"
                 :notes (and help (list (list (format nil "help: ~A" help))))))

(defun field-lifetime-errors (syn)
  "The errors that the type SYN of a field is, which has to name every
lifetime that it has."
  (let ((errors '()))
    (type-names syn nil nil
                (lambda (loc sure)
                  (when (and sure loc)
                    (push (missing-lifetime-error (list loc)) errors))
                  nil))
    (nreverse errors)))

(defun written-lifetime-errors (tree)
  "The errors in TREE, all that was read of a program, that are of
lifetimes which had to be written and were not."
  (let ((errors '()))
    (labels ((fields (fields)
               ;; each is (name type pub)
               (dolist (field fields)
                 (setf errors (append errors (field-lifetime-errors (second field))))))
             (walk (x)
               (when (consp x)
                 (cond ((and (eq (car x) :fn) (eq (second x) :name))
                        (let ((flow (signature-flow x)))
                          (when (flow-certain flow)
                            (let ((text (lenders-text (flow-lenders flow))))
                              (setf errors
                                    (append errors
                                            (list (missing-lifetime-error
                                                   (flow-missing flow)
                                                   (and text
                                                        (format nil "this function's return type ~
                                                                     contains a borrowed value, ~A"
                                                                text)))))))))
                        (walk (getf (cdr x) :body)))
                       ((and (eq (car x) :mod) (eq (second x) :name) (getf (cdr x) :source))
                        ;; (the module of a file: what is wrong in it is said of that file)
                        (with-source ((getf (cdr x) :source))
                          (walk (getf (cdr x) :items))))
                       ((and (eq (car x) :struct) (eq (second x) :name))
                        (fields (getf (cdr x) :fields)))
                       ((and (eq (car x) :enum) (eq (second x) :name))
                        (dolist (variant (getf (cdr x) :variants))
                          (fields (getf variant :fields))))
                       (t (loop for tail on x
                                while (consp tail)
                                do (walk (car tail))))))))
      (walk tree))
    errors))
