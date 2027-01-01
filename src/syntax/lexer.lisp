;;;; lexer.lisp -- Rust source text -> tokens

(in-package :clrust.compiler)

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
   ;; which time this is that the same thing is said of the same place, where
   ;; rustc says it more than once: see *SAID-AGAIN*
   (again :initarg :again :initform nil :reader compile-error-again)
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
                         ;; (what rustc calls help says so itself; and the
                         ;; lines of a note that has several begin under the first)
                         (format s "~% ~A = ~:[note: ~;~]~A~@[ (at ~{~D:~D~})~]"
                                 margin (eql 0 (search "help: " text))
                                 (with-output-to-string (out)
                                   (loop for c across text
                                         do (write-char c out)
                                            (when (char= c #\Newline)
                                              (dotimes (i (+ width 10)) (write-char #\Space out)))))
                                 (and at-line (list at-line at-col))))))))
             (dolist (other (compile-error-more c))
               (format s "~2%~A" other)))))

(defun source-line (line)
  "Line LINE (counting from 1) of the text being compiled, or NIL."
  (let ((text (or *source-text*
                  ;; (of a crate that was kept the text is let go of: see kept.lisp)
                  (and *source-name* (ignore-errors (read-file *source-name*)))))
        (start 0))
    (when (and text line)
      (loop repeat (1- line)
            do (let ((newline (position #\Newline text :start start)))
                 (if newline
                     (setf start (1+ newline))
                     (return-from source-line nil))))
      (subseq text start (position #\Newline text :start start)))))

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

(defvar *said-again* nil
  "Which time it is that the errors made now say what has been said of the
same place already: 2 the second time. What is found twice over is one
mistake, and is said once (SAME-COMPILE-ERROR-P); but rustc says twice that a
type has no Debug where both of the values that `assert_eq!` is to show are
of it, and that is how many times it is said here.")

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
                  :incomplete incomplete :code code :label label :again *said-again*
                  :unsaid (and (member code '("E0404" "E0405" "E0422" "E0424" "E0425" "E0433" "E0531")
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
       (eql (compile-error-again a) (compile-error-again b))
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
  at
  ;; the comments before it that document something, the last first: each
  ;; (inner-p text line col). To a macro they are attributes: see
  ;; WITH-DOC-ATTRIBUTES there
  docs)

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

(defun lex-unterminated (line col code what &optional (incomplete t))
  "Signal that WHAT, which starts at LINE and COL, has no end in the text: in
rustc's words, and with its number CODE. INCOMPLETE: more text could end it,
so the prompt goes on reading."
  (error (compile-error line col (format nil "unterminated ~A" what)
                        :incomplete incomplete :code code)))

(defun lex-fault (line col fmt &rest args)
  "Something is wrong with a literal, at LINE and COL, and the text can be
read in spite of it, as rustc reads it: this is said with whatever else is
wrong with the program (see KEEP-EXPANSION-ERROR). Where the errors of a
program are not kept, it is signalled here and now."
  (keep-expansion-error (compile-error line col (apply #'format nil fmt args))))

(defun escaped-char (c)
  "The character C as rustc writes it where it says what is wrong with it:
itself, or how Rust would have it escaped."
  (let ((code (char-code c)))
    (cond ((<= #x20 code #x7e) (string c))
          ((char= c #\Tab) "\\t")
          ((char= c #\Newline) "\\n")
          ((char= c #\Return) "\\r")
          (t (format nil "\\u{~(~X~)}" code)))))

(defun hex-digit (c)
  "What the character C is worth as a hexadecimal digit of Rust's, which is
one of ASCII's: NIL if it is none, or if C is NIL."
  (and c (< (char-code c) 128) (digit-char-p c 16)))

;;; ------------------------------------------------------------------
;;; The text of a file
;;;
;;; This is the one step between a file and the lexer, and it is rustc's: a
;;; text that went through it has plain line ends and nothing before its
;;; first token that is not Rust, so that nothing after this has to know of
;;; either.

(defun script-line-p (text)
  "Does TEXT begin with a line for whoever runs the file as a script,
`#!/usr/bin/env ...`? Not if a `[` is the first thing after the `#!`, whatever
white space and comments there are between: that is an attribute, which is
Rust. (A comment that documents something is something, to rustc, and so the
line before it is for a script.)"
  (let ((n (length text)) (pos 2))
    (flet ((at (i) (and (< i n) (char text i))))
      (and (eql (at 0) #\#)
           (eql (at 1) #\!)
           (loop
             (let ((c (at pos)))
               (cond ((null c) (return t))
                     ((member c '(#\Space #\Tab #\Newline #\Return #\Page)) (incf pos))
                     ((and (char= c #\/) (eql (at (1+ pos)) #\/))
                      (when (or (eql (at (+ pos 2)) #\!)
                                (and (eql (at (+ pos 2)) #\/) (not (eql (at (+ pos 3)) #\/))))
                        (return t))
                      (setf pos (or (position #\Newline text :start pos) n)))
                     ((and (char= c #\/) (eql (at (1+ pos)) #\*))
                      (when (or (eql (at (+ pos 2)) #\!)
                                (and (eql (at (+ pos 2)) #\*)
                                     (not (member (at (+ pos 3)) '(#\* #\/)))))
                        (return t))
                      ;; (one comment may be inside another)
                      (let ((depth 0))
                        (loop
                          (cond ((null (at (1+ pos))) (return-from script-line-p t))
                                ((and (char= (at pos) #\/) (char= (at (1+ pos)) #\*))
                                 (incf depth)
                                 (incf pos 2))
                                ((and (char= (at pos) #\*) (char= (at (1+ pos)) #\/))
                                 (incf pos 2)
                                 (when (zerop (decf depth)) (return)))
                                (t (incf pos))))))
                     (t (return (char/= c #\[))))))))))

(defun source-text (text)
  "TEXT is all that a file holds. => the text to read as Rust, which is what
rustc reads of the file: without the byte-order mark that it may begin with;
with every CR LF made a plain line end; and with nothing on a first line
that is for whoever runs the file as a script (see SCRIPT-LINE-P). That line
is still there, so that every other line has the number it has in the file.
=> TEXT itself, where none of this is to be done."
  (let* ((marked (and (plusp (length text)) (char= (char text 0) (code-char #xFEFF))))
         (text (if marked (subseq text 1) text))
         (text (if (script-line-p text)
                   (subseq text (or (position-if (lambda (c) (member c '(#\Newline #\Return))) text)
                                    (length text)))
                   text)))
    (if (search '(#\Return #\Newline) text)
        (with-output-to-string (out)
          (let ((n (length text)) (start 0))
            (loop
              (let ((cr (search '(#\Return #\Newline) text :start2 start)))
                (write-string text out :start start :end (or cr n))
                (unless cr (return))
                (setf start (1+ cr))))))
        text)))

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
  (let ((pos 0) (line 1) (col 1) (n (length src)) (toks '())
        ;; in a string that has an escape which is wrong: where what the
        ;; string spells goes on, past the rest of that escape
        (mute 0)
        (docs '()))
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
             (when docs (setf (tok-docs tok) docs docs '()))
             (push tok toks)))
         (note-doc (start l c block)
           ;; `///` and `//!`, `/**` and `/*!`, up to here; and not `////`,
           ;; `/***` or `/**/`
           (let* ((end (if block (- pos 2) pos))
                  (mark (and (> end (+ start 2)) (char src (+ start 2))))
                  (after (and (> end (+ start 3)) (char src (+ start 3))))
                  (own (if block #\* #\/)))
             (when (or (eql mark #\!)
                       (and (eql mark own) (not (eql after own))))
               (push (list (char= mark #\!) (subseq src (+ start 3) end) l c start pos) docs))))
         (looking-at (s)
           (let ((end (+ pos (length s))))
             (and (<= end n) (string= s src :start2 pos :end2 end))))
         (skip-block-comment (l c)
           (adv) (adv)
           (let ((depth 1))
             (loop
               (cond ((>= pos n) (lex-unterminated l c "E0758" "block comment"))
                     ((looking-at "/*") (adv) (adv) (incf depth))
                     ((looking-at "*/") (adv) (adv)
                      (when (zerop (decf depth)) (return)))
                     (t (adv))))))
         (scan-escape (mode limit bl bc)
           ;; Just past a backslash, which is at line BL and column BC, in a
           ;; literal that ends at LIMIT of the text. MODE is what the literal
           ;; is: :STR, :CHAR, :BYTES, :BYTE, or :C for c"...", where a byte
           ;; that an escape gives stands as OS-BYTES has it. => the character that the
           ;; escape spells, which for the last two has the code of a byte;
           ;; or NIL where it is no escape of Rust's, and then that has been
           ;; said. This goes as rustc's `scan_escape` does, so that what is
           ;; said, where, and how much of the text was taken for the escape
           ;; are all as they are there.
           (let ((at-l line) (at-c col)
                 (bytes (and (member mode '(:bytes :byte)) t)))
             (labels ((take ()
                        ;; the next character of the literal, if it has one
                        (when (< pos limit)
                          (setf at-l line at-c col)
                          (adv)))
                      (wrong (fmt &rest args) ; at the backslash
                        (apply #'lex-fault bl bc fmt args)
                        nil)
                      (wrong-char (fmt c) ; at the character that was just taken
                        (lex-fault at-l at-c fmt (escaped-char c))
                        nil))
               (let ((e (take)))
                 (case e
                   ((nil) (wrong "invalid trailing slash in literal"))
                   (#\n #\Newline) (#\r #\Return) (#\t #\Tab) (#\\ #\\) (#\0 (code-char 0))
                   (#\' #\') (#\" #\")
                   (#\x
                    (let ((hi (take)))
                      (cond ((null hi) (wrong "numeric character escape is too short"))
                            ((not (hex-digit hi))
                             (wrong-char "invalid character in numeric character escape: `~A`" hi))
                            (t
                             (let ((lo (take)))
                               (cond ((null lo) (wrong "numeric character escape is too short"))
                                     ((not (hex-digit lo))
                                      (wrong-char "invalid character in numeric character escape: `~A`"
                                                  lo))
                                     (t
                                      (let ((value (+ (* 16 (hex-digit hi)) (hex-digit lo))))
                                        ;; (a byte may be any; a character of
                                        ;; this kind is one of ASCII's)
                                        (cond ((or bytes (< value 128)) (code-char value))
                                              ((eq mode :c) (code-char (+ #xDC00 value)))
                                              (t (wrong "out of range hex escape")))))))))))
                   (#\u
                    (if (not (eql (take) #\{))
                        (wrong "incorrect unicode escape sequence")
                        (let ((c (take)))
                          (flet ((skip-it ()
                                   ;; what is left of it, up to its brace, is
                                   ;; no part of what the literal spells
                                   (let ((close (position #\} src :start pos :end limit)))
                                     (when close (setf mute (1+ close))))))
                            (cond ((null c) (wrong "unterminated unicode escape"))
                                  ((char= c #\_)
                                   (skip-it)
                                   (wrong-char "invalid start of unicode escape: `~A`" c))
                                  ((char= c #\}) (wrong "empty unicode escape"))
                                  ((not (hex-digit c))
                                   (skip-it)
                                   (wrong-char "invalid character in unicode escape: `~A`" c))
                                  (t
                                   (let ((value (hex-digit c)) (digits 1))
                                     (loop
                                       (let ((c (take)))
                                         (cond ((null c)
                                                (return (wrong "unterminated unicode escape")))
                                               ((char= c #\_))
                                               ((char= c #\})
                                                (return
                                                  (cond ((> digits 6) (wrong "overlong unicode escape"))
                                                        (bytes (wrong "unicode escape in byte string"))
                                                        ((or (> value #x10FFFF) (<= #xD800 value #xDFFF))
                                                         (wrong "invalid unicode character escape"))
                                                        (t (code-char value)))))
                                               ((not (hex-digit c))
                                                (skip-it)
                                                (return (wrong-char "invalid character in unicode ~
                                                                     escape: `~A`"
                                                                    c)))
                                               (t (incf digits)
                                                  (when (<= digits 6)
                                                    (setf value (+ (* value 16) (hex-digit c)))))))))))))))
                   (t (wrong-char (if bytes
                                      "unknown byte escape: `~A`"
                                      "unknown character escape: `~A`")
                                  e)))))))
         (emit-text (text bytes l c p)
           ;; a string, or for b"..." the bytes it spells: every character of
           ;; one is ASCII or came from a \x escape, so its code is its byte
           (case bytes
             ((nil) (emit :str text l c p))
             ;; (and for c"..." those of its UTF-8, with the 0 that ends them)
             (:c (emit :c-str (concatenate 'simple-vector (os-bytes text) '(0)) l c p))
             (t (emit :bytes (map 'simple-vector #'char-code text) l c p))))
         (no-zero (ch bytes l c)
           ;; CH, a character of a c"...", may not be what ends one
           (when (and (eq bytes :c) (eql ch (code-char 0)))
             (lex-fault l c "null characters in C string literals are not supported")))
         (lex-string (l c p &optional bytes)
           (adv)                        ; opening quote
           ;; It ends at the first quote that has no backslash of its own
           ;; before it; and then what is between the two is gone over.
           (let ((limit (let ((i pos))
                          (loop
                            (cond ((>= i n) (return nil))
                                  ((char= (char src i) #\") (return i))
                                  ((and (char= (char src i) #\\) (< (1+ i) n)
                                        (member (char src (1+ i)) '(#\\ #\")))
                                   (incf i 2))
                                  (t (incf i))))))
                 (out (make-string-output-stream)))
             (unless limit (lex-unterminated l c "E0765" "double quote string"))
             (setf mute 0)
             (loop while (< pos limit)
                   do (let* ((at pos) (cl line) (cc col) (ch (adv)))
                        (cond ((char/= ch #\\)
                               (no-zero ch bytes cl cc)
                               (cond ((and (eq bytes t) (> (char-code ch) 127))
                                      (lex-fault cl cc "non-ASCII character in byte string literal"))
                                     ((>= at mute) (write-char ch out))))
                              ;; a backslash at the end of a line spells nothing, and
                              ;; nor does the white space that the next lines start with
                              ((eql (peek) #\Newline)
                               (loop while (and (< pos limit)
                                                (member (peek) '(#\Space #\Tab #\Newline #\Return)))
                                     do (adv)))
                              (t (let ((e (scan-escape (case bytes ((nil) :str) (:c :c) (t :bytes))
                                                       limit cl cc)))
                                   (no-zero e bytes cl cc)
                                   (when (and e (>= at mute)) (write-char e out)))))))
             (adv)                      ; closing quote
             (emit-text (get-output-stream-string out) bytes l c p)))
         (lex-raw-string (l c p &optional bytes)
           (adv)                        ; the r
           (let ((hashes 0))
             (loop while (eql (peek) #\#) do (adv) (incf hashes))
             (cond ((null (peek)) (lex-unterminated l c "E0748" "raw string"))
                   ((char/= (peek) #\")
                    (lex-error l c nil "found invalid character; only `#` is allowed in raw string ~
                                        delimitation: ~A"
                               (escaped-char (peek)))))
             (adv)                      ; opening quote
             (let* ((closer (concatenate 'string "\"" (make-string hashes :initial-element #\#)))
                    (start pos)
                    (end (search closer src :start2 pos))
                    (clean t))
               (unless end (lex-unterminated l c "E0748" "raw string"))
               (loop while (< pos end)
                     do (let ((cl line) (cc col) (ch (adv)))
                          (no-zero ch bytes cl cc)
                          (when (and (eq bytes t) (> (char-code ch) 127))
                            (setf clean nil)
                            (lex-fault cl cc "non-ASCII character in raw byte string literal"))))
               (dotimes (i (length closer)) (adv))
               (emit-text (if clean
                              (subseq src start end)
                              (remove-if (lambda (ch) (> (char-code ch) 127)) (subseq src start end)))
                          bytes l c p))))
         (lex-quote (l c p &optional byte)
           ;; At the quote of a character or of a lifetime; or, with BYTE, of
           ;; a byte, whose `b` was at L and C. Which it is, and where it
           ;; ends, are told as rustc tells them.
           (let ((first (peek 1)) (second (peek 2)))
             (if (and (not byte) first (not (eql second #\'))
                      (or (ident-start-p first) (char<= #\0 first #\9)))
                 ;; a lifetime; or more than one character between quotes
                 (progn
                   (adv) (adv)
                   (loop while (ident-char-p (peek)) do (adv))
                   (cond ((eql (peek) #\')
                          (adv)
                          (lex-fault l c "character literal may only contain one codepoint")
                          (emit :char first l c p))
                         (t (unless (ident-start-p first)
                              (lex-fault l c "lifetimes cannot start with a number"))
                            (emit :lifetime (subseq src (1+ p) pos) l c p))))
                 (multiple-value-bind (limit ended)
                     (if (and (eql second #\') (not (eql first #\\)))
                         (+ pos 2)       ; one character
                         (let ((i (1+ pos)))
                           (loop
                             (cond ((>= i n) (return (values nil t)))
                                   ((char= (char src i) #\') (return i))
                                   ((or (char= (char src i) #\/)
                                        (and (char= (char src i) #\Newline)
                                             (not (and (< (1+ i) n) (char= (char src (1+ i)) #\')))))
                                    (return nil))
                                   ((char= (char src i) #\\) (incf i 2))
                                   (t (incf i))))))
                   (unless limit
                     (if byte
                         (lex-unterminated line col "E0763" "byte constant" ended)
                         (lex-unterminated l c "E0762" "character literal" ended)))
                   (adv)                ; opening quote
                   (let ((value nil))
                     (if (= pos limit)
                         (lex-fault line col "empty character literal")
                         (let* ((cl line) (cc col) (ch (adv)))
                           (setf value
                                 (cond ((char= ch #\\) (scan-escape (if byte :byte :char) limit cl cc))
                                       ((member ch '(#\Newline #\Tab #\'))
                                        (lex-fault cl cc "~:[character~;byte~] constant must be escaped: `~A`"
                                                   byte (escaped-char ch))
                                        nil)
                                       ((and byte (> (char-code ch) 127))
                                        (lex-fault cl cc "non-ASCII character in byte literal")
                                        nil)
                                       (t ch)))
                           ;; (of one that goes on, this is said only if
                           ;; there was nothing else to say)
                           (when (and value (< pos limit))
                             (lex-fault l c "character literal may only contain one codepoint"))
                           (loop while (< pos limit) do (adv))))
                     (adv)              ; closing quote
                     ;; (what stands for one that is wrong is of no account)
                     (if byte
                         (emit :int (cons (char-code (or value #\?)) :u8) l c p)
                         (emit :char (or value #\?) l c p)))))))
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
            ((looking-at "//")
             (loop until (or (>= pos n) (eql (peek) #\Newline)) do (adv))
             (note-doc p l c nil))
            ((looking-at "/*")
             (skip-block-comment l c)
             (note-doc p l c t))
            ((char= ch #\") (lex-string l c p))
            ;; (`r#` begins a raw string wherever it does not begin a name, as
            ;; in `r#type`: see below)
            ((and (char= ch #\r) (or (eql (peek 1) #\")
                                     (and (eql (peek 1) #\#) (not (ident-start-p (peek 2))))))
             (lex-raw-string l c p))
            ;; byte strings: b"..." and br"..." are the bytes of their text
            ((and (char= ch #\b) (eql (peek 1) #\")) (adv) (lex-string l c p t))
            ((and (char= ch #\b) (eql (peek 1) #\r) (member (peek 2) '(#\" #\#)))
             (adv)
             (lex-raw-string l c p t))
            ;; and c"..." and cr"..." are text for C
            ((and (char= ch #\c) (eql (peek 1) #\")) (adv) (lex-string l c p :c))
            ((and (char= ch #\c) (eql (peek 1) #\r) (member (peek 2) '(#\" #\#)))
             (adv)
             (lex-raw-string l c p :c))
            ;; byte literal: b'a' is a u8
            ((and (char= ch #\b) (eql (peek 1) #\')) (adv) (lex-quote l c p t))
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
               (unless punct (lex-error l c nil "unknown start of token: ~A" (escaped-char ch)))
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
