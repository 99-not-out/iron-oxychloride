;;;; proc-macros.lisp -- procedural macros (docs/adr/0034): a function of a
;;;; crate of its own that is given tokens, and gives the tokens that are read
;;;; in place of them.
;;;;
;;;; Such a crate is compiled as any other is. What is here is the way to it
;;;; and back: which macro an attribute, a name in a `#[derive(..)]` or a call
;;;; means; what it is given, out of what the lexer read; and what is made of
;;;; what it gives. The crate `proc_macro`, whose types it is written with, is
;;;; src/library/proc_macro.rs: the functions here whose names begin with PM-
;;;; are what that calls.

(in-package :clrust.compiler)

;;; ------------------------------------------------------------------
;;; Places
;;;
;;; A `Span` is a number: of a token in *PM-SPANS*, which is where it is and
;;; whose names it has. The first is where the macro was called, and the
;;; second is there as well, but a variable or a label with that span is the
;;; macro's own, as one is that a `macro_rules!` writes.

(defvar *pm-spans* nil
  "While a procedural macro runs: a vector of the tokens that its spans are.")

(defun pm-span-number (tok)
  (vector-push-extend tok *pm-spans*)
  (1- (length *pm-spans*)))

(defun pm-tok (span)
  "The token that SPAN is. (One that a macro kept from an earlier call is
none of this one's.)"
  (if (and *pm-spans* (< span (length *pm-spans*)))
      (aref *pm-spans* span)
      (if *pm-spans* (aref *pm-spans* 0) (make-tok :eof nil 1 1))))

(defun pm-running-p () (and *pm-spans* t))

(defun pm-call-site () 0)
(defun pm-mixed-site () 1)

(defun tok-across (from to)
  "A token for all that is from FROM to TO, which are of one text."
  (let ((whole (copy-tok from)))
    (setf (tok-docs whole) '())
    (when (and (eq (tok-src from) (tok-src to)) (tok-end to) (tok-pos from) (<= (tok-pos from) (tok-end to)))
      (setf (tok-end whole) (tok-end to)))
    whole))

(defun pm-across (from to)
  (pm-span-number (tok-across (pm-tok from) (pm-tok to))))

(defun pm-resolved-at (place names)
  (let ((tok (copy-tok (pm-tok place))))
    (setf (tok-ctx tok) (tok-ctx (pm-tok names)))
    (pm-span-number tok)))

(defun pm-edge (span end)
  (let* ((tok (copy-tok (pm-tok span)))
         (src (tok-src tok)))
    (if (not end)
        (setf (tok-end tok) (tok-pos tok))
        (when (and src (tok-pos tok) (tok-end tok))
          (let* ((to (min (tok-end tok) (length src)))
                 (newline (position #\Newline src :start (tok-pos tok) :end to :from-end t)))
            (cond (newline
                   (incf (tok-line tok) (count #\Newline src :start (tok-pos tok) :end to))
                   (setf (tok-col tok) (- to newline)))
                  (t (incf (tok-col tok) (- to (tok-pos tok)))))
            (setf (tok-pos tok) to))))
    (pm-span-number tok)))

(defun pm-source (tok)
  "What *TEXT-SOURCES* has of the text that TOK is of."
  (or (foreign-source tok) (list *source-text* *source-name* *line-offset*)))

(defun pm-line (span)
  (let ((tok (pm-tok span)))
    (+ (tok-line tok) (or (third (pm-source tok)) 0))))

(defun pm-column (span) (tok-col (pm-tok span)))

(defun pm-file (span)
  (princ-to-string (or (second (pm-source (pm-tok span))) "")))

(defun pm-on-disk-p (span)
  (and *source-file* (probe-file (sb-ext:parse-native-namestring (pm-file span))) t))

(defun pm-offset (span end)
  "How many bytes of its file there are before where SPAN starts, or ends."
  (let* ((tok (pm-tok span))
         (src (tok-src tok))
         (at (if end (tok-end tok) (tok-pos tok))))
    (if (and src at)
        (length (sb-ext:string-to-octets src :external-format :utf-8 :end (min at (length src))))
        0)))

(defun pm-source-text (span)
  (let* ((tok (pm-tok span)) (src (tok-src tok)))
    (if (and src (tok-pos tok) (tok-end tok) (<= (tok-pos tok) (tok-end tok) (length src)))
        (some (subseq src (tok-pos tok) (tok-end tok)))
        :none)))

;;; ------------------------------------------------------------------
;;; From the lexer's tokens to what a macro is given
;;;
;;; The two differ in little: a name, a sign of one character, a literal, or
;;; what is in a pair of brackets is a tree to Rust. `->` is two signs, of
;;; which the first is joined to the next; `'a` is a sign and a name; and what a
;;; comment documents is an attribute.

(defconstant +pm-end+ 0)
(defconstant +pm-ident+ 1)
(defconstant +pm-raw-ident+ 2)
(defconstant +pm-punct+ 3)
(defconstant +pm-literal+ 4)
(defconstant +pm-open+ 5)
(defconstant +pm-close+ 6)

(defconstant +pm-kept+ 3
  "What JOINED is of a bracket that is none, in a stream that is as it was.")

(defvar *pm-in* '()
  "What is still to be taken by the crate `proc_macro` from here: each
(kind text span joined). JOINED is 0 of a token that stands by itself, 1 of one
that the next stands right against, and 2 of a sign that another sign does.")

(defvar *pm-now* nil "The one of *PM-IN* that is being taken.")

(defun pm-next ()
  (setf *pm-now* (pop *pm-in*))
  (if *pm-now* (first *pm-now*) +pm-end+))

(defun pm-text () (second *pm-now*))
(defun pm-span () (third *pm-now*))
(defun pm-joined () (fourth *pm-now*))

(defun sign-char-p (c)
  (and (find c "=<>!~+-*/%^&|@.,;:#$?") t))

(defun sign-follows-p (tok)
  "Does a sign stand right against the end of the sign TOK, where that was
written?"
  (let ((src (tok-src tok)) (end (tok-end tok)))
    (and (not (tok-alone tok)) src end
         (< end (length src))
         (sign-char-p (char src end)))))

(defun escaped-doc (text)
  "TEXT, which a comment says, between the quotes of a literal."
  (with-output-to-string (out)
    (loop for c across text do (write-string (char-escape-debug c) out))))

(defun tokens-to-take (toks &key here)
  "The tokens TOKS, a sequence, as *PM-IN* has them. HERE: they are all where
the macro was called, as those of a text are that it has read."
  (let ((out '()))
    (labels ((put (kind text tok joined)
               (push (list kind text (if here 0 (pm-span-number tok)) joined) out))
             (signs (text tok last)
               ;; (each of them where it is itself)
               (loop with end = (1- (length text))
                     for i from 0 to end
                     for own = (if (zerop end) tok (copy-tok tok))
                     do (unless (or here (zerop end))
                          (incf (tok-col own) i)
                          (when (tok-pos own)
                            (incf (tok-pos own) i)
                            (setf (tok-end own) (1+ (tok-pos own)))))
                        (put +pm-punct+ (string (char text i)) own (if (< i end) 2 last))))
             (doc (doc like)
               (destructuring-bind (inner text line col start end) doc
                 (let ((tok (make-tok :eof nil line col start end (tok-src like))))
                   (setf (tok-ctx tok) (tok-ctx like))
                   (put +pm-punct+ "#" tok (if inner 0 1))
                   (when inner (put +pm-punct+ "!" tok 0))
                   (put +pm-open+ "[" tok 1)
                   (put +pm-ident+ "doc" tok 0)
                   (put +pm-punct+ "=" tok 0)
                   (put +pm-literal+ (format nil "\"~A\"" (escaped-doc text)) tok 1)
                   (put +pm-close+ "]" tok 0)))))
      (map nil
           (lambda (tok)
             (dolist (doc (reverse (tok-docs tok))) (doc doc tok))
             (let ((val (tok-val tok)) (joined (if (tok-alone tok) 0 1)))
               (case (tok-kind tok)
                 (:eof)
                 (:group-open (put +pm-open+ "" tok +pm-kept+))
                 (:group-close (put +pm-close+ "" tok joined))
                 ((:ident :kw)
                  (put (if (raw-word-p tok) +pm-raw-ident+ +pm-ident+)
                       ;; (the crate itself is to be told from a `crate` that was written)
                       (if (and (equal val "crate") (own-crate-tok-p tok)) "$crate" val)
                       tok joined))
                 (:lifetime
                  (put +pm-punct+ "'" tok 2)
                  (put +pm-ident+ (string-left-trim "'" (tok-text tok)) tok joined))
                 (:punct
                  (cond ((open-bracket-p tok) (put +pm-open+ val tok joined))
                        ((close-bracket-p tok) (put +pm-close+ val tok joined))
                        (t (signs val tok (if (sign-follows-p tok) 2 joined)))))
                 (t (put +pm-literal+ (tok-text tok) tok joined)))))
           toks))
    (nreverse out)))

(defun unclosed-trouble (toks)
  "What rustc says of TOKS, those of a text, if their brackets do not fit."
  (let ((open '()))
    (loop for tok across toks
          do (cond ((eq (tok-kind tok) :eof))
                   ((open-bracket-p tok) (push (tok-val tok) open))
                   ((close-bracket-p tok)
                    (unless (equal (cdr (assoc (pop open) '(("(" . ")") ("[" . "]") ("{" . "}"))
                                               :test #'equal))
                                   (tok-val tok))
                      (return-from unclosed-trouble
                        (format nil "unexpected closing delimiter: `~A`" (tok-val tok)))))))
    (and open "this file contains an unclosed delimiter")))

(defun pm-lex (text)
  "TEXT is to be a stream: have its tokens there to take. => what is wrong with
it, or an empty string."
  (handler-case
      (let* ((toks (let ((*line-offset* 0)) (tokenize text)))
             (trouble (unclosed-trouble toks)))
        (cond (trouble)
              (t (setf *pm-in* (tokens-to-take toks :here t))
                 "")))
    ;; (which rustc says of the program as well, whatever becomes of this)
    (rust-compile-error (e)
      (when *pm-spans*
        (keep-expansion-error (token-error (pm-tok 0) (compile-error-message e)
                                           :code (compile-error-code e))))
      "failed to parse to tokenstream")))

(defun pm-literal-trouble (text)
  "What is wrong with TEXT as one literal, or an empty string."
  (let* ((toks (handler-case (coerce (tokenize text) 'list)
                 (rust-compile-error () '())))
         (toks (remove :eof toks :key #'tok-kind))
         (minus (and toks (tok-is (first toks) :punct "-")))
         (it (if minus (second toks) (first toks))))
    (cond ((or (null it)
               (not (member (tok-kind it) '(:int :float :str :char :bytes :c-str))))
           "not a literal")
          ((and minus (not (member (tok-kind it) '(:int :float))))
           "non-numeric literal may not be negated")
          ((and minus (/= (tok-pos it) 1)) "comment or whitespace after minus")
          ((or (/= (tok-pos (first toks)) 0) (/= (tok-end it) (length text)))
           "comment or whitespace around literal")
          (t ""))))

(defun pm-identifier-p (text)
  (and (plusp (length text))
       (ident-start-p (char text 0))
       (every #'ident-char-p text)))

;;; ------------------------------------------------------------------
;;; And back

(defstruct (sink (:constructor make-sink ()))
  "Where the tokens are gathered that a stream is made of."
  (toks '())                            ; the last first
  (run '())                             ; the signs that are joined to what comes next: (char span joined)
  quote                                 ; the span of a `'` that the name of a lifetime is to follow
  (kept '()))                           ; of each bracket that is none and is open: is it there?

(defvar *pm-out* '() "The sinks that there are, the innermost first.")

(defvar *pm-words* (make-hash-table :test 'equal :synchronized t)
  "The text of a token that a macro wrote -> that token, to make others of.")

(defun word-token (text)
  "A token that is read from TEXT, which is that of one."
  (or (gethash text *pm-words*)
      (let ((tok (svref (tokenize text) 0)))
        ;; (names and signs come again and again, and a literal need not)
        (when (< (length text) 32) (setf (gethash text *pm-words*) tok))
        tok)))

(defun own-crate-tok-p (tok)
  "Is TOK, a `crate`, what `$crate` is in a macro of this crate?"
  (equal (tok-src tok) "$crate"))

(defun sink-token (sink text span joined)
  "The token of TEXT, for SINK: where SPAN is."
  (let* ((place (pm-tok span))
         (at (tok-place place))
         (tok (cond ((string= text "$crate") (make-tok :ident "crate" 1 1 0 6 "$crate"))
                    ((macro-crate-name-p text) (make-tok :ident text 1 1 0 6 "$crate"))
                    (t (copy-tok (word-token text)))))
         (whole (foreign-source place)))
    (setf (tok-line tok) (tok-line at)
          (tok-col tok) (tok-col at)
          (tok-ctx tok) (tok-ctx place)
          (tok-alone tok) (eql joined 0))
    ;; (its own text is where its characters are, and what it is of says which
    ;; file it is in)
    (when whole
      (let ((text (copy-seq (tok-src tok))))
        (setf (gethash text *text-sources*) whole
              (tok-src tok) text)))
    (push tok (sink-toks sink))))

(defun settle-signs (sink)
  "The signs that SINK has kept back, as the fewest tokens that they are:
`>`, `>` and `=`, each joined to the next, are `>>=`."
  (loop with run = (nreverse (shiftf (sink-run sink) '()))
        while run
        do (let* ((text (map 'string #'first run))
                  (sign (or (find-if (lambda (sign)
                                       (and (<= (length sign) (length text))
                                            (string= sign text :end2 (length sign))))
                                     *puncts*)
                            (subseq text 0 1)))
                  (length (length sign)))
             (sink-token sink sign (second (first run)) (third (nth (1- length) run)))
             (setf run (nthcdr length run)))))

(defun pm-begin () (push (make-sink) *pm-out*) nil)

(defun pm-put (kind text span joined)
  (let ((sink (first *pm-out*)))
    (cond ((and (= kind +pm-punct+) (string= text "'")) (settle-signs sink) (setf (sink-quote sink) span))
          ((= kind +pm-punct+)
           (push (list (char text 0) span joined) (sink-run sink))
           (when (/= joined 2) (settle-signs sink)))
          (t
           (settle-signs sink)
           (let ((quote (shiftf (sink-quote sink) nil)))
             (cond ((and quote (= kind +pm-ident+))
                    (sink-token sink (concatenate 'string "'" text) quote joined))
                   ((= kind +pm-raw-ident+)
                    (sink-token sink (concatenate 'string "r#" text) span joined))
                   ;; What a `macro_rules!` matched as one thing is still that
                   ;; to what reads it, in a stream that is given back as it
                   ;; was. Once a macro has taken it apart, or has made it, rustc
                   ;; passes over such a bracket.
                   ((string= text "")
                    (if (= kind +pm-open+)
                        (push (= joined +pm-kept+) (sink-kept sink))
                        (setf joined (if (pop (sink-kept sink)) +pm-kept+ 0)))
                    (when (= joined +pm-kept+)
                      (push (copy-tok (pm-tok span)) (sink-toks sink))))
                   ;; a number that is less than none
                   ((and (= kind +pm-literal+) (char= (char text 0) #\-))
                    (sink-token sink "-" span 1)
                    (sink-token sink (subseq text 1) span joined))
                   (t (sink-token sink text span joined)))))))
  nil)

(defun sink-tokens (sink)
  "The tokens of SINK, in order."
  (settle-signs sink)
  (reverse (sink-toks sink)))

(defun pm-printed ()
  (let ((toks (coerce (sink-tokens (pop *pm-out*)) 'simple-vector)))
    (tokens-string toks 0 (length toks))))

;;; ------------------------------------------------------------------
;;; Which macro is meant
;;;
;;; The macros of a crate that are procedural are among those that it exports,
;;; each an RMACRO with the name of its function. A derive, an attribute and a
;;; macro that is called may have the same name, and a trait may as well: which
;;; of them is meant is told by where the name stands.

(defun note-proc-macro (attrs item)
  "ITEM is a function with ATTRS on it. If one of those makes a procedural
macro of it, the crate exports that."
  (dolist (attr attrs)
    (let* ((how (cdr (assoc (first attr) '(("proc_macro_derive" . :derive)
                                           ("proc_macro_attribute" . :attribute)
                                           ("proc_macro" . nil))
                            :test #'equal)))
           (name (getf (cdr item) :name)))
      (when (member (first attr) '("proc_macro_derive" "proc_macro_attribute" "proc_macro") :test #'equal)
        (let ((macro (make-rmacro (if (eq how :derive) (second attr) name) '() nil)))
          (setf (rmacro-kind macro) how
                (rmacro-function macro) name
                (rmacro-export macro) t)
          (push macro *macro-exports*))))))

(defun proc-macros-in-sight-p ()
  "Does a crate that this one may name give it a procedural macro?"
  (and *crate*
       (loop for (nil . other) in (crate-externs *crate*)
               thereis (find-if #'rmacro-function (macros-given-by other)))))

(defun find-proc-macro (kind path)
  "The macro of the KIND, :DERIVE or :ATTRIBUTE, that PATH names, a list of
names; or NIL."
  (let* ((name (car (last path)))
         (known (cdr (assoc (first path) *crate-names* :test #'equal))))
    (if (cdr path)
        (macro-by-path (if known (cons known (rest (butlast path))) (butlast path)) name kind)
        (or (macro-called name *macro-scope* kind)
            (macro-called name *macros-by-glob* kind)
            ;; (a `use` counts wherever in its module it stands, and may have it
            ;; from another `use` in another: if one further on has the name, or
            ;; has all there is of something, it is this)
            (let ((own (if (assoc name *names-used* :test #'equal)
                           (cdr (assoc name *names-used* :test #'equal))
                           (and (assoc :all *names-used*) name))))
              (and own
                   (loop for (nil . other) in (crate-externs *crate*)
                           thereis (macro-called own (macros-given-by other) kind))))))))

;;; ------------------------------------------------------------------
;;; Calling one

(defun proc-macro-stream (toks)
  "TOKS as the crate `proc_macro` has them."
  (let ((*pm-in* (tokens-to-take toks)))
    (funcall (proc-macro-function "__take"))))

(defun proc-macro-function (name)
  "The Lisp function that NAME is, a function of the crate `proc_macro`."
  (fsig-sym (gethash name (crate-fns (crate-for "RUST.PROC-MACRO")))))

(defun run-proc-macro (macro from to &rest given)
  "What MACRO gives for GIVEN, each a sequence of tokens: a list of tokens, or
:FAILED. It is called from the token FROM to TO, which is where what goes wrong
is said to be."
  (let* ((site (tok-across from to))
         (*pm-spans* (make-array 200 :adjustable t :fill-pointer 0))
         (*pm-out* (list (make-sink)))
         (*more-environment* *crate-environment*)
         (function (gethash (rmacro-function macro) (crate-fns (rmacro-crate macro)))))
    (pm-span-number site)
    (let ((own (copy-tok site)))
      (setf (tok-ctx own) (append (tok-ctx site) (list (make-expansion macro from))))
      (pm-span-number own))
    (flet ((failed (message &optional said)
             (keep-expansion-error
              (let ((e (token-error from message)))
                (when said
                  (setf (slot-value e 'notes)
                        (append (slot-value e 'notes) (list (list (format nil "help: message: ~A" said))))))
                e))
             (return-from run-proc-macro :failed)))
      (when (or (eq (rmacro-crate macro) *crate*) (null function))
        (failed "can't use a procedural macro from the same crate that defines it"))
      (when (>= *expansion-depth* *recursion-limit*)
        (failed (format nil "recursion limit reached while expanding `~A`" (rmacro-name macro))))
      (handler-case
          (funcall (proc-macro-function "__give")
                   (apply (fsig-sym function) (mapcar #'proc-macro-stream given)))
        (rust-panic (p)
          (failed (ecase (rmacro-kind macro)
                    (:derive "proc-macro derive panicked")
                    (:attribute "custom attribute panicked")
                    ((nil) "proc macro panicked"))
                  (panic-message p)))
        (sb-kernel::control-stack-exhausted ()
          (failed (format nil "`~A` overflowed its stack" (rmacro-name macro)))))
      (sink-tokens (first *pm-out*)))))

(defun tokens-to-read (toks fallback)
  "TOKS, a list of what a macro gave, as the parser is to have them."
  (coerce (append toks (list (end-token :expansion (car (last toks)) fallback)))
          'simple-vector))

(defun proc-macro-written (macro from to given)
  "What EXPAND-CALL gives for a procedural macro, called by name from the token
FROM to TO: the tokens, or NIL."
  (let ((toks (run-proc-macro macro from to given)))
    (if (eq toks :failed) nil (tokens-to-read toks from))))

(defun read-what-was-given (toks from reader &optional trouble)
  "TOKS, which a macro gave that was called at FROM, read by READER up to their
end. If they are not what was to be there, that is said, and TROUBLE of the macro;
and NIL is given."
  (let ((*expansion-depth* (1+ *expansion-depth*)))
    (handler-case
        (with-expansion ((tokens-to-read toks from))
          (when *expansion-watch* (funcall *expansion-watch* from *toks*))
          (prog1 (funcall reader)
            (unless (at-eof)
              (rust-error (cur) "expected an item, found ~A" (describe-tok (cur))))))
      (rust-compile-error (e)
        (keep-expansion-error e)
        (when trouble (keep-expansion-error (token-error from trouble)))
        nil))))

;;; ------------------------------------------------------------------
;;; Attributes and derives
;;;
;;; What stands on an item is gone through in order, as rustc does it. A
;;; derive is given the item, without the derives that came before it, and
;;; what it writes is read beside the item; what an attribute writes is read in
;;; the item's place.

(defun attribute-tokens (attr)
  "The tokens of ATTR, which PARSE-ATTRIBUTES read, as they were written, or as
they would be if a `cfg_attr` had not been around them."
  (let ((place (gethash attr *attribute-places*)))
    (and place
         (destructuring-bind (toks from to at) place
           (let ((own (loop for i from from below to collect (svref toks i))))
             (if (= at from)
                 own
                 (let ((sign (copy-tok (svref toks at)))
                       (open (position-if (lambda (tok) (tok-is tok :punct "[")) toks :start at)))
                   (setf (tok-docs sign) '())
                   (append (list sign (svref toks open)) own
                           (list (svref toks (1- (tree-end toks open))))))))))))

(defun only-docs (tok)
  "What TOK documents, where TOK itself is not to be there."
  (when (and tok (tok-docs tok))
    (let ((docs (make-tok :eof nil (tok-line tok) (tok-col tok) nil nil (tok-src tok))))
      (setf (tok-docs docs) (tok-docs tok)
            (tok-ctx docs) (tok-ctx tok))
      (list docs))))

(defun attribute-path-and-given (attr)
  "ATTR as an attribute macro's: the path that it names, its tokens in the
brackets after that, and the first and the last of all its tokens."
  (let* ((toks (remove-if (lambda (tok) (member (tok-kind tok) '(:group-open :group-close)))
                          (attribute-tokens attr)))
         (inside (cddr toks))
         (path '()))
    (when (tok-is (first inside) :punct "::") (pop inside))
    (loop while (word-tok-p (first inside))
          do (push (tok-val (pop inside)) path)
          while (tok-is (first inside) :punct "::")
          do (pop inside))
    (values (nreverse path)
            (if (and inside (open-bracket-p (first inside)))
                (butlast (rest inside) 2)
                '())
            (first toks)
            (car (last toks)))))

(defun attribute-macro-among (attrs)
  "The first of ATTRS that is a procedural macro's => (values attr macro given from to)."
  (dolist (attr attrs)
    (when (and (gethash attr *attribute-places*)
               (not (equal (first attr) "derive")))
      (multiple-value-bind (path given from to) (attribute-path-and-given attr)
        (let ((macro (and path (find-proc-macro :attribute path))))
          (when macro
            (return (values attr macro given from to))))))))

(defun derives-by-macro (attr)
  "Those that ATTR, a `#[derive(..)]`, names which are procedural macros: each
(macro . path). They are taken out of ATTR, which is left with the library's."
  (let ((ours '()) (theirs '()))
    (dolist (path (derive-paths attr))
      (let ((macro (find-proc-macro :derive path)))
        (if macro (push (cons macro path) theirs) (push path ours))))
    (when theirs
      (setf ours (nreverse ours)
            (cdr attr) (mapcar (lambda (path) (car (last path))) ours)
            (gethash attr *derive-paths*) ours))
    (nreverse theirs)))

(defun tokens-configured (toks from to edits)
  "The tokens of TOKS from FROM up to TO with EDITS made, each (from to tokens):
what a #[cfg] left out, and what a #[cfg_attr] stands for."
  (let ((out '()) (edits (sort (copy-list edits) #'< :key #'first)))
    (loop with i = from
          while (< i to)
          do (loop while (and edits (< (first (first edits)) i)) do (pop edits))
             (if (and edits (= (first (first edits)) i))
                 (destructuring-bind (from to new) (pop edits)
                   (declare (ignore from))
                   (setf out (revappend new out)
                         i to))
                 (progn (push (svref toks i) out)
                        (incf i))))
    (nreverse out)))

(defun tokens-of-item (attrs gone tokens)
  "What a macro is given of an item that ATTRS are on, and that TOKENS are the
rest of. Those of ATTRS that are GONE are over, and of them only what was
documented in front of them is left."
  (append (loop for one in (or (gethash attrs *attributes-written*) attrs)
                append (cond ((tok-p one) (list one))
                             ((member one gone) (only-docs (first (attribute-tokens one))))
                             (t (attribute-tokens one))))
          tokens))

(defun derives-among (attrs)
  "The procedural derives that ATTRS, which are on an item, have in them: a list
of (attr macro path), in order. They are taken out of ATTRS."
  (loop for attr in attrs
        when (equal (first attr) "derive")
          append (loop for (macro . path) in (derives-by-macro attr)
                       collect (list attr macro path))))

(defun items-derived (derives attrs tokens)
  "The items that DERIVES, as DERIVES-AMONG gives them, write for the item that
ATTRS are on and that TOKENS are the rest of."
  (loop for (attr macro path) in derives
        append (destructuring-bind (from . to) (derived-at attr path)
                 (let ((gave (run-proc-macro
                              macro from to
                              (tokens-of-item
                               attrs
                               (remove "derive" (ldiff attrs (rest (member attr attrs)))
                                       :key #'first :test-not #'equal)
                               tokens))))
                   (if (eq gave :failed)
                       '()
                       (read-what-was-given gave from #'items-to-the-end
                                            "proc-macro derive produced unparsable tokens"))))))

(defun item-ahead ()
  "The tokens of the item at the cursor, its attributes being behind it, as they
are: to read an item changes some, `>>` for one. A vector."
  (let ((from *pos*))
    (skip-configured-out)
    (prog1 (map 'simple-vector #'copy-tok (subseq *toks* from *pos*))
      (setf *pos* from))))

(defun item-and-configured (tokens reader)
  "What READER makes of the item at the cursor, which has TOKENS; and a list of
what its #[cfg]s leave of those."
  (let* ((from *pos*)
         (*configured* (list nil))
         (item (funcall reader)))
    (values item
            (tokens-configured tokens 0 (length tokens)
                               (loop for (start end new) in (car *configured*)
                                     collect (list (- start from) (- end from) new))))))

(defun derived-at (attr path)
  "The tokens that PATH, one that the derive ATTR names, starts and ends with."
  (let* ((loc (segment-loc path 0))
         (end (segment-loc path (1- (length path))))
         (toks (attribute-tokens attr)))
    (flet ((at (loc)
             (or (find-if (lambda (tok) (and (word-tok-p tok) (equal (tok-loc tok) loc))) toks)
                 (first toks))))
      (cons (at loc) (at end)))))

(defun items-to-the-end ()
  "The items up to the end of what is being read."
  (loop do (skip-empty-vis)
        while (item-begins-p)
        append (spliced-items (parse-item))))

(defun parse-item-by-macro (attrs attr macro given at to reader)
  "ATTR, one of ATTRS, which are on the item at the cursor, is that of MACRO, an
attribute macro: go past the item, and read with READER what the macro writes
for it. The derives that stand before ATTR are made for the item as it is."
  (let* ((tokens (item-ahead))
         (before (remove "derive" (ldiff attrs (member attr attrs)) :key #'first :test-not #'equal))
         (derives (derives-among before))
         (derived (and derives
                       (items-derived derives attrs
                                      (let ((*toks* (tokens-to-read (map 'list #'copy-tok tokens) at))
                                            (*pos* 0))
                                        (nth-value 1 (item-and-configured
                                                      tokens (lambda () (parse-item-plainly '() nil))))))))
         (gave (run-proc-macro macro at to given
                               (tokens-of-item attrs (cons attr before) (coerce tokens 'list))))
         (items (and (not (eq gave :failed)) (read-what-was-given gave at reader))))
    (skip-configured-out)
    ;; (the library's derives are made of the item, and that is this one now)
    (let ((item (find-if (lambda (item) (member (car item) '(:struct :enum))) items)))
      (when (and item before)
        (setf (getf (cdr item) :attrs) (append before (getf (cdr item) :attrs)))))
    (append items derived)))

(defun member-by-macro-p (attrs)
  "Is one of ATTRS, which are on a member of an `impl` or a trait, a procedural
macro's?"
  (and attrs (not *skim*) (proc-macros-in-sight-p) (attribute-macro-among attrs) t))

(defun parse-member-by-macro (attrs reader)
  "The members that the attribute macro among ATTRS makes of the one at the
cursor, read by READER."
  (multiple-value-bind (attr macro given at to) (attribute-macro-among attrs)
    (parse-item-by-macro attrs attr macro given at to reader)))

(defun parse-item-with-macros (attrs inner)
  "PARSE-ITEM, where a procedural macro may be among ATTRS."
  (multiple-value-bind (attr macro given at to) (attribute-macro-among attrs)
    (if attr
        (list :spliced :items (parse-item-by-macro attrs attr macro given at to #'items-to-the-end))
        (let ((derives (derives-among attrs)))
          (if (null derives)
              (parse-item-plainly attrs inner)
              (multiple-value-bind (item tokens)
                  (item-and-configured (item-ahead) (lambda () (parse-item-plainly attrs inner)))
                (if (and (consp item) (member (car item) '(:struct :enum :union)))
                    (list :spliced :items (cons item (items-derived derives attrs tokens)))
                    item)))))))
