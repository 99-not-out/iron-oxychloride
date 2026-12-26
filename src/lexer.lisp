;;;; lexer.lisp -- Rust source text -> tokens

(in-package :clrust)

;;; ------------------------------------------------------------------
;;; Compile errors

(defvar *source-name* nil "Name of the file/buffer being compiled, for messages.")

(defvar *source-text* nil "The text being compiled, for the excerpts in error messages.")
(defvar *line-offset* 0
  "Added to reported line numbers: non-zero when compiling part of a buffer.")

(defvar *source-file* nil
  "The file that the program being compiled was read from, if it was read
from one: a module that it says is in a file of its own, `mod name;`, is
looked for beside it.")

(defvar *module-files* '()
  "While a program is compiled: the names of the files that its modules were
read from, in the order they were read. What is wrong in the program's own
file is said first, and then what is wrong in each of these.")

(defmacro with-source ((source) &body body)
  "Run BODY where the text being compiled is what SOURCE says it is, a list
(text name line-offset): the file of a module, say, whose items are checked
among those of the rest of the program. With NIL, it is what it was."
  (let ((s (gensym "SOURCE")))
    `(let* ((,s ,source)
            (*source-text* (if ,s (first ,s) *source-text*))
            (*source-name* (if ,s (second ,s) *source-name*))
            (*line-offset* (if ,s (third ,s) *line-offset*)))
       ,@body)))

(define-condition rust-compile-error (error)
  ((message :initarg :message :reader compile-error-message)
   (line :initarg :line :initform nil :reader compile-error-line)
   (col :initarg :col :initform nil :reader compile-error-col)
   (source :initarg :source :initform nil :reader compile-error-source)
   (excerpt :initarg :excerpt :initform nil :reader compile-error-excerpt)
   ;; true when the input merely stopped too early (the REPL keeps reading)
   (incomplete :initarg :incomplete :initform nil :reader compile-error-incomplete-p)
   ;; rustc's number for the mistake, "E0382", where what is refused is what
   ;; rustc refuses and for its reason
   (code :initarg :code :initform nil :reader compile-error-code)
   ;; said beside the mark under the excerpt: "value borrowed here after move"
   (label :initarg :label :initform nil :reader compile-error-label)
   ;; what else there is to say, in the order to say it: each (text), or
   ;; (text line col excerpt) where it is about another place in the text
   (notes :initarg :notes :initform nil :reader compile-error-notes)
   ;; true of a name that nothing was found for, where what a name means is
   ;; not known for sure: nothing is said of it (see NAMES-IN-DOUBT-P)
   (unsaid :initarg :unsaid :initform nil :reader compile-error-unsaid-p)
   ;; the other errors found in the same program, to be reported after this one
   (more :initarg :more :initform nil :accessor compile-error-more))
  (:report (lambda (c s)
             (format s "error~@[[~A]~]: ~A" (compile-error-code c) (compile-error-message c))
             (let* ((line (compile-error-line c)) (col (compile-error-col c))
                    (shown (and line (compile-error-excerpt c)))
                    (notes (compile-error-notes c))
                    ;; the lines of the text that are shown have their numbers in one column
                    (width (reduce #'max (mapcar (lambda (number) (length (princ-to-string number)))
                                                 (cons (or line 0)
                                                       (and shown (remove nil (mapcar #'second notes)))))))
                    (margin (make-string width :initial-element #\Space))
                    (last nil))
               (flet ((excerpt (number text at mark said)
                        ;; (what is about the line just shown goes under it:
                        ;; and a line of another text is another line, though
                        ;; it has the same number)
                        (unless (and (eql number (car last)) (equal text (cdr last)))
                          (format s "~% ~A |~% ~vD | ~A"
                                  margin width number (substitute #\Space #\Tab text)))
                        (setf last (cons number text))
                        (format s "~% ~A | ~A~A~@[ ~A~]"
                                margin (make-string (max 0 (1- at)) :initial-element #\Space)
                                mark said)))
                 (when line
                   (format s "~%  --> ~@[~A:~]~D:~D" (compile-error-source c) line col)
                   (when shown
                     (excerpt line shown col "^" (compile-error-label c))))
                 (dolist (note notes)
                   (destructuring-bind (text &optional at-line at-col at-text) note
                     (if (and shown at-text)
                         (excerpt at-line at-text at-col "-" text)
                         ;; (what rustc calls help says so itself)
                         (format s "~% ~A = ~:[note: ~;~]~A~@[ (at ~{~D:~D~})~]"
                                 margin (eql 0 (search "help: " text)) text
                                 (and at-line (list at-line at-col))))))))
             (dolist (other (compile-error-more c))
               (format s "~2%~A" other)))))

(defun source-line (line)
  "Line LINE (counting from 1) of the text being compiled, or NIL."
  (when (and *source-text* line)
    (let ((start 0))
      (loop repeat (1- line)
            do (let ((newline (position #\Newline *source-text* :start start)))
                 (if newline
                     (setf start (1+ newline))
                     (return-from source-line nil))))
      (subseq *source-text* start (position #\Newline *source-text* :start start)))))

(defun literal-char-loc (line col index)
  "Where in the text being compiled character INDEX of a string is written,
the string that the literal at LINE and COL spells: (line . col). A character
may be written as an escape, and so as more than one. NIL if it cannot be
found: there is no text, or what is there is not a string literal."
  (let* ((src *source-text*)
         (n (length src))
         (pos (and src
                   (let ((start 0))
                     (loop repeat (1- line)
                           do (let ((newline (position #\Newline src :start start)))
                                (if newline
                                    (setf start (1+ newline))
                                    (return-from literal-char-loc nil))))
                     (+ start (1- col))))))
    (when (and pos (< pos n))
      (labels ((peek () (and (< pos n) (char src pos)))
               (adv ()
                 (let ((c (char src pos)))
                   (incf pos)
                   (if (char= c #\Newline) (setf line (1+ line) col 1) (incf col))
                   c)))
        (case (peek)
          (#\"
           (adv)
           (let ((count 0))
             (loop
               (cond ((or (null (peek)) (char= (peek) #\")) (return nil))
                     ;; a backslash at the end of a line spells nothing, and
                     ;; nor does the white space that the next line starts with
                     ((and (char= (peek) #\\) (< (1+ pos) n) (char= (char src (1+ pos)) #\Newline))
                      (adv)
                      (loop while (member (peek) '(#\Space #\Tab #\Newline #\Return)) do (adv)))
                     ((= count index) (return (cons line col)))
                     ((char= (peek) #\\)
                      (adv)
                      (case (and (peek) (adv))
                        (#\x (when (peek) (adv)) (when (peek) (adv)))
                        (#\u (loop while (and (peek) (char/= (adv) #\})))))
                      (incf count))
                     (t (adv) (incf count))))))
          (#\r
           (adv)
           (loop while (eql (peek) #\#) do (adv))
           (when (eql (peek) #\")
             (adv)
             (dotimes (i index)
               (if (peek) (adv) (return-from literal-char-loc nil)))
             (cons line col))))))))

(defun compile-error (line col message &key incomplete code label notes)
  "The error that MESSAGE is, at LINE and COL of the text being compiled.
LABEL is said beside the mark under that line. NOTES is what else there is to
say: each (text), or (text line col) where it is about another place in the
text; or (text line col excerpt) where it is about a place in another text,
of which EXCERPT is the line, or NIL."
  (make-condition 'rust-compile-error
                  :message message
                  :line (and line (+ line *line-offset*)) :col col
                  :source *source-name* :excerpt (source-line line)
                  :incomplete incomplete :code code :label label
                  :unsaid (and (member code '("E0405" "E0422" "E0424" "E0425" "E0433" "E0531")
                                       :test #'equal)
                               (names-in-doubt-p))
                  :notes (loop for note in notes
                               collect (destructuring-bind (text &optional at-line at-col
                                                            &rest elsewhere)
                                           note
                                         (cond (elsewhere note)
                                               (at-line (list text (+ at-line *line-offset*) at-col
                                                              (source-line at-line)))
                                               (t (list text)))))))

(defun signal-compile-error (line col incomplete message)
  (error (compile-error line col message :incomplete incomplete)))

(defun headline (message)
  "The first line of MESSAGE."
  (subseq message 0 (position #\Newline message)))

(defun same-compile-error-p (a b)
  "Do A and B say the same thing about the same place, and point at the same
other places as they do so? (What they say of those places may differ: the
same mistake in two instances of something generic is one mistake, though
the types that are named are not the same.)"
  (and (eql (compile-error-line a) (compile-error-line b))
       (eql (compile-error-col a) (compile-error-col b))
       (equal (compile-error-source a) (compile-error-source b))
       (equal (compile-error-code a) (compile-error-code b))
       (string= (headline (compile-error-message a)) (headline (compile-error-message b)))
       (equal (mapcar #'cdr (compile-error-notes a)) (mapcar #'cdr (compile-error-notes b)))))

(defstruct (tok (:constructor make-tok (kind val line col &optional pos end src)))
  kind val line col
  ;; where in SRC, the text that it was read from, it starts and ends
  pos end src
  ;; true unless the token that comes next stands right against it: `a` in
  ;; `a + b`, and neither of `a+`. What a macro writes is printed by this
  ;; (see TOKENS-STRING in macros.lisp).
  alone
  ;; the macro expansions that wrote it, the latest last: see macros.lisp
  ctx
  ;; for what a macro matched and wrote again: the `$name` that it wrote it
  ;; for, where rustc says what is wrong with its being there
  site
  ;; for what a macro matched as a token tree and wrote, when a macro had
  ;; written it as one before: the `$name` that it was written for this time,
  ;; which is where the token is from then on, for all that is said of it (see
  ;; WRITTEN-AS-TREE in macros.lisp)
  at)

(defvar *text-sources* (make-hash-table :test 'eq :weakness :key :synchronized t)
  "A text that was read as Rust -> (text name line-offset), which is what
WITH-SOURCE takes: the file of a token is found by the text it was read from.")

(defun note-text-source (text)
  "TEXT is about to be read, as the file that *SOURCE-NAME* names. => TEXT."
  (setf (gethash text *text-sources*) (list text *source-name* *line-offset*))
  text)

(defun foreign-source (tok)
  "If the token TOK is not of the text that is being read -- a macro that is
defined in one file wrote it where another file calls it -- the text that it
is of, as WITH-SOURCE takes it. Else NIL."
  (let ((src (tok-src tok)))
    (and src
         (not (eq src *source-text*))
         (values (gethash src *text-sources*)))))

(defun token-error (tok message &rest keys)
  "The error that MESSAGE is, at the token TOK: in the file that TOK is in,
whichever is being read. KEYS are COMPILE-ERROR's, but for its notes, which
are these: if a macro wrote TOK, the error says which call of the macro it
was for (see CALL-NOTES)."
  (with-source ((foreign-source tok))
    (apply #'compile-error (tok-line tok) (tok-col tok) message
           :notes (call-notes tok)
           keys)))

(defun tok-itself (tok)
  "TOK, to point at where it was written, whatever it is there for (see TOK-PLACE)."
  (if (tok-site tok)
      (let ((own (copy-tok tok)))
        (setf (tok-site own) nil)
        own)
      tok))

(defun tok-place (tok)
  "The token to point at, when something is wrong with TOK being where it
is: TOK itself, but for what a macro wrote for one of its variables, which is
there because the variable is."
  (or (tok-site tok) (tok-at tok) tok))

(defun tok-text (tok)
  "TOK as it was written."
  (let ((src (tok-src tok)) (pos (tok-pos tok)) (end (tok-end tok)))
    (if (and src pos end (<= pos end (length src)))
        (subseq src pos end)
        (princ-to-string (tok-val tok)))))

(defun raw-word-p (tok)
  "Is TOK a name written `r#name`?"
  (and (eq (tok-kind tok) :ident)
       (let ((src (tok-src tok)) (pos (tok-pos tok)) (end (tok-end tok)))
         (and src pos end (<= (+ pos 2) end (length src))
              (char= (char src pos) #\r)
              (char= (char src (1+ pos)) #\#)))))

(defun lex-error (line col incomplete fmt &rest args)
  (signal-compile-error line col incomplete (apply #'format nil fmt args)))

;;; ------------------------------------------------------------------
;;; Tables

(defparameter *keywords*
  '("as" "break" "const" "continue" "else" "enum" "extern" "false" "fn" "for"
    "if" "impl" "in" "let" "loop" "match" "mod" "move" "mut" "pub" "ref"
    "return" "static" "struct" "trait" "true" "type" "unsafe" "use" "where"
    "while" "dyn"))

(defparameter *puncts*                  ; longest first
  '("<<=" ">>=" "..." "..=" "::" "->" "<-" "=>" "==" "!=" "<=" ">=" "&&" "||" "+="
    "-=" "*=" "/=" "%=" "^=" "&=" "|=" "<<" ">>" ".." "+" "-" "*" "/" "%" "^"
    "!" "&" "|" "=" "<" ">" "@" "." "," ";" ":" "#" "$" "?" "~" "(" ")" "["
    "]" "{" "}"))

(defparameter *int-suffixes*
  '("i8" "i16" "i32" "i64" "i128" "isize" "u8" "u16" "u32" "u64" "u128" "usize"))

(defun ident-start-p (c) (and c (or (alpha-char-p c) (char= c #\_))))
(defun ident-char-p (c) (and c (or (alphanumericp c) (char= c #\_))))

;;; ------------------------------------------------------------------
;;; The lexer proper

(defun tokenize (src)
  "Turn the string SRC into a vector of TOKs, ending with an :eof token."
  (let ((pos 0) (line 1) (col 1) (n (length src)) (toks '()))
    (labels
        ((peek (&optional (k 0))
           (let ((i (+ pos k))) (if (< i n) (char src i) nil)))
         (adv ()
           (let ((c (char src pos)))
             (incf pos)
             (if (char= c #\Newline) (setf line (1+ line) col 1) (incf col))
             c))
         (emit (kind val l c p)
           ;; the token before this one is alone if anything stood between the two
           (let ((before (first toks)))
             (when before
               (setf (tok-alone before) (or (eq kind :eof) (/= (tok-end before) p)))))
           (let ((tok (make-tok kind val l c p pos src)))
             (when (eq kind :eof) (setf (tok-alone tok) t))
             (push tok toks)))
         (looking-at (s)
           (let ((end (+ pos (length s))))
             (and (<= end n) (string= s src :start2 pos :end2 end))))
         (skip-block-comment (l c)
           (adv) (adv)
           (let ((depth 1))
             (loop
               (cond ((>= pos n) (lex-error l c t "unterminated block comment"))
                     ((looking-at "/*") (adv) (adv) (incf depth))
                     ((looking-at "*/") (adv) (adv)
                      (when (zerop (decf depth)) (return)))
                     (t (adv))))))
         (read-escape (l c)
           ;; just past the backslash; returns a character, or NIL for a
           ;; line continuation
           (when (>= pos n) (lex-error l c t "unterminated escape"))
           (let ((e (adv)))
             (case e
               (#\n #\Newline) (#\r #\Return) (#\t #\Tab) (#\\ #\\) (#\0 (code-char 0))
               (#\' #\') (#\" #\")
               (#\x (let ((h (make-string 2)))
                      (setf (char h 0) (adv) (char h 1) (adv))
                      (code-char (parse-integer h :radix 16))))
               (#\u (unless (eql (peek) #\{) (lex-error line col nil "expected { after \\u"))
                (adv)
                (let ((start pos))
                  (loop until (or (>= pos n) (eql (peek) #\})) do (adv))
                  (prog1 (code-char (parse-integer (remove #\_ (subseq src start pos)) :radix 16))
                    (adv))))
               (#\Newline (loop while (and (peek) (member (peek) '(#\Space #\Tab #\Newline #\Return)))
                                do (adv))
                nil)
               (t (lex-error line col nil "unknown character escape: \\~A" e)))))
         (emit-text (text bytes l c p)
           ;; a string, or for b"..." the bytes it spells: every character of
           ;; one is ASCII or came from a \x escape, so its code is its byte
           (if bytes
               (emit :bytes (map 'simple-vector #'char-code text) l c p)
               (emit :str text l c p)))
         (byte-string-char (ch)
           (when (> (char-code ch) 127)
             (lex-error line col nil "non-ASCII character in a byte string literal: `~A` (write its ~
                                      bytes, as in \\xc3\\xa9)"
                        ch)))
         (lex-string (l c p &optional bytes)
           (adv)                        ; opening quote
           (let ((out (make-string-output-stream)))
             (loop
               (when (>= pos n) (lex-error l c t "unterminated string literal"))
               (let ((ch (adv)))
                 (cond ((char= ch #\") (return))
                       ((char= ch #\\)
                        (when (and bytes (eql (peek) #\u))
                          (lex-error line col nil "unicode escape in a byte string literal: write the ~
                                                   bytes, as in \\xe2\\x82\\xac"))
                        (let ((e (read-escape l c))) (when e (write-char e out))))
                       (t (when bytes (byte-string-char ch))
                          (write-char ch out)))))
             (emit-text (get-output-stream-string out) bytes l c p)))
         (lex-raw-string (l c p &optional bytes)
           (adv)                        ; the r
           (let ((hashes 0))
             (loop while (eql (peek) #\#) do (adv) (incf hashes))
             (adv)                      ; opening quote
             (let* ((closer (concatenate 'string "\"" (make-string hashes :initial-element #\#)))
                    (start pos))
               (loop
                 (when (>= pos n) (lex-error l c t "unterminated raw string literal"))
                 (when (looking-at closer)
                   (let ((s (subseq src start pos)))
                     (dotimes (i (length closer)) (adv))
                     (emit-text s bytes l c p)
                     (return)))
                 (let ((ch (adv)))
                   (when bytes (byte-string-char ch)))))))
         (lex-quote (l c p)
           ;; a char literal or a lifetime
           (cond ((eql (peek 1) #\\)
                  (adv) (adv)
                  (let ((ch (read-escape l c)))
                    (unless (eql (peek) #\') (lex-error l c nil "unterminated character literal"))
                    (adv)
                    (emit :char ch l c p)))
                 ((and (peek 1) (eql (peek 2) #\'))
                  (adv)
                  (let ((ch (adv))) (adv) (emit :char ch l c p)))
                 ((ident-start-p (peek 1))
                  (adv)
                  (let ((start pos))
                    (loop while (ident-char-p (peek)) do (adv))
                    (emit :lifetime (subseq src start pos) l c p)))
                 ((null (peek 1)) (lex-error l c t "unterminated character literal"))
                 (t (lex-error l c nil "stray ' in program"))))
         (digits (radix)
           (let ((start pos))
             (loop while (and (peek) (or (digit-char-p (peek) radix) (char= (peek) #\_)))
                   do (adv))
             (remove #\_ (subseq src start pos))))
         (suffix ()
           (when (ident-start-p (peek))
             (let ((start pos))
               (loop while (ident-char-p (peek)) do (adv))
               (subseq src start pos))))
         (lex-number (l c p after-dot)
           (let ((radix 10))
             (when (and (eql (peek) #\0) (member (peek 1) '(#\x #\o #\b)))
               (setf radix (ecase (peek 1) (#\x 16) (#\o 8) (#\b 2)))
               (adv) (adv))
             (let* ((int-part (digits radix))
                    (frac nil) (expo nil))
               (when (string= int-part "") (lex-error l c nil "malformed number literal"))
               (when (and (= radix 10) (not after-dot))
                 ;; 1.5 is a float; 1..2 is a range; 1.max(2) is a method call
                 (when (and (eql (peek) #\.) (peek 1) (digit-char-p (peek 1)))
                   (adv)
                   (setf frac (digits 10)))
                 (when (and (eql (peek) #\.) (null frac)
                            (not (eql (peek 1) #\.)) (not (ident-start-p (peek 1))))
                   (adv)
                   (setf frac "0"))
                 (when (and (member (peek) '(#\e #\E))
                            (or (and (peek 1) (digit-char-p (peek 1)))
                                (and (member (peek 1) '(#\+ #\-)) (peek 2) (digit-char-p (peek 2)))))
                   (adv)
                   (let ((sign (cond ((eql (peek) #\-) (adv) -1) ((eql (peek) #\+) (adv) 1) (t 1))))
                     (setf expo (* sign (parse-integer (digits 10)))))))
               (let ((suf (suffix)))
                 (cond ((or frac expo (member suf '("f32" "f64") :test #'equal))
                        (unless (member suf '(nil "f32" "f64") :test #'equal)
                          (lex-error l c nil "invalid suffix `~A` for float literal" suf))
                        (let ((value (* (+ (parse-integer int-part)
                                           (if frac (/ (parse-integer frac) (expt 10 (length frac))) 0))
                                        (expt 10 (or expo 0)))))
                          (emit :float (cons value (and suf (intern (string-upcase suf) :keyword))) l c p)))
                       (t
                        (unless (or (null suf) (member suf *int-suffixes* :test #'string=))
                          (lex-error l c nil "invalid suffix `~A` for number literal" suf))
                        (emit :int (cons (parse-integer int-part :radix radix)
                                         (and suf (intern (string-upcase suf) :keyword)))
                              l c p))))))))
      (loop
        (let ((ch (peek)) (l line) (c col) (p pos))
          (cond
            ((null ch) (emit :eof nil l c p) (return))
            ((member ch '(#\Space #\Tab #\Newline #\Return #\Page)) (adv))
            ((looking-at "//") (loop until (or (>= pos n) (eql (peek) #\Newline)) do (adv)))
            ((looking-at "/*") (skip-block-comment l c))
            ((char= ch #\") (lex-string l c p))
            ((and (char= ch #\r) (or (eql (peek 1) #\")
                                     (and (eql (peek 1) #\#) (member (peek 2) '(#\" #\#)))))
             (lex-raw-string l c p))
            ;; byte strings: b"..." and br"..." are the bytes of their text
            ((and (char= ch #\b) (eql (peek 1) #\")) (adv) (lex-string l c p t))
            ((and (char= ch #\b) (eql (peek 1) #\r)
                  (or (eql (peek 2) #\")
                      (and (eql (peek 2) #\#) (member (peek 3) '(#\" #\#)))))
             (adv)
             (lex-raw-string l c p t))
            ((and (char= ch #\b) (eql (peek 1) #\') (peek 2))
             ;; byte literal: b'a' is a u8
             (adv) (adv)
             (let ((b (if (eql (peek) #\\) (progn (adv) (read-escape l c)) (adv))))
               (unless (eql (peek) #\') (lex-error l c nil "unterminated byte literal"))
               (adv)
               (emit :int (cons (char-code b) :u8) l c p)))
            ((char= ch #\') (lex-quote l c p))
            ((digit-char-p ch)
             (lex-number l c p (let ((prev (first toks)))
                                 (and prev (eq (tok-kind prev) :punct)
                                      (string= (tok-val prev) ".")))))
            ;; a raw identifier: `r#type` is the name `type`, though the word
            ;; alone is one that Rust keeps for itself
            ((and (char= ch #\r) (eql (peek 1) #\#) (ident-start-p (peek 2)))
             (adv) (adv)
             (let ((start pos))
               (loop while (ident-char-p (peek)) do (adv))
               (let ((word (subseq src start pos)))
                 (when (member word '("crate" "self" "super" "Self" "_") :test #'string=)
                   (lex-error l c nil "`~A` cannot be a raw identifier" word))
                 (emit :ident word l c p))))
            ((ident-start-p ch)
             (loop while (ident-char-p (peek)) do (adv))
             (let ((word (subseq src p pos)))
               (if (member word *keywords* :test #'string=)
                   (emit :kw word l c p)
                   (emit :ident word l c p))))
            (t
             (let ((punct (find-if #'looking-at *puncts*)))
               (unless punct (lex-error l c nil "unexpected character `~A`" ch))
               (dotimes (i (length punct)) (adv))
               (emit :punct punct l c p)))))))
    (coerce (nreverse toks) 'simple-vector)))

(defun input-complete-p (src)
  "True when SRC is lexically complete: no open strings, comments or brackets.
The REPL uses this to decide whether to keep reading lines."
  (handler-case
      (let ((depth 0))
        (loop for tok across (tokenize src)
              when (eq (tok-kind tok) :punct)
                do (cond ((member (tok-val tok) '("(" "[" "{") :test #'string=) (incf depth))
                         ((member (tok-val tok) '(")" "]" "}") :test #'string=) (decf depth))))
        (<= depth 0))
    (rust-compile-error (e) (not (compile-error-incomplete-p e)))))
