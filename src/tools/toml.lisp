;;;; toml.lisp -- a reader of TOML, which is what a Cargo.toml is written in.
;;;;
;;;; A table is a hash table of its keys, which are strings. An array is a
;;;; vector, a string a string, a number a number, and the two truth values are
;;;; :TRUE and :FALSE. A date or a time is what was written, as a string:
;;;; nothing in a manifest is one.

(in-package :clrust.compiler)

(define-condition toml-error (error)
  ((message :initarg :message :reader toml-error-message)
   (line :initarg :line :reader toml-error-line)
   (file :initarg :file :initform nil :accessor toml-error-file))
  (:report (lambda (e stream)
             (format stream "~A~%  --> ~@[~A:~]~D" (toml-error-message e)
                     (toml-error-file e) (toml-error-line e)))))

(defun make-toml-table () (make-hash-table :test 'equal))

(defstruct (toml-text (:conc-name toml-) (:constructor make-toml-text (text)))
  text
  (pos 0))

(defun toml-fail (in fmt &rest args)
  (error 'toml-error :message (apply #'format nil fmt args)
                     :line (1+ (count #\Newline (toml-text in) :end (min (toml-pos in)
                                                                         (length (toml-text in)))))))

(defun toml-peek (in &optional (ahead 0))
  "The character that is AHEAD of the next one, or NIL at the end."
  (let ((at (+ (toml-pos in) ahead)))
    (and (< at (length (toml-text in))) (char (toml-text in) at))))

(defun toml-next (in)
  (prog1 (toml-peek in) (incf (toml-pos in))))

(defun toml-ahead-p (in string)
  (let ((end (+ (toml-pos in) (length string))))
    (and (<= end (length (toml-text in)))
         (string= string (toml-text in) :start2 (toml-pos in) :end2 end))))

(defun toml-blank (in)
  "Go past spaces and tabs."
  (loop while (member (toml-peek in) '(#\Space #\Tab)) do (toml-next in)))

(defun toml-line-over (in)
  "Go past what may follow a value on its line: a comment, and the line's end."
  (toml-blank in)
  (when (eql (toml-peek in) #\#)
    (loop until (member (toml-peek in) '(nil #\Newline)) do (toml-next in)))
  (when (eql (toml-peek in) #\Return) (toml-next in))
  (case (toml-peek in)
    ((nil))
    (#\Newline (toml-next in))
    (t (toml-fail in "expected newline, `#`"))))

(defun toml-space (in)
  "Go past blanks, comments and the ends of lines, as between the parts of an array."
  (loop
    (case (toml-peek in)
      ((#\Space #\Tab #\Newline #\Return) (toml-next in))
      (#\# (loop until (member (toml-peek in) '(nil #\Newline)) do (toml-next in)))
      (t (return)))))

(defun toml-escape (in)
  "The character that the escape says whose `\\` has been read."
  (let ((c (toml-next in)))
    (flet ((code (digits)
             (let ((n 0))
               (dotimes (i digits)
                 (setf n (+ (* 16 n) (or (let ((c (toml-next in))) (and c (digit-char-p c 16)))
                                         (toml-fail in "invalid unicode value escape sequence")))))
               (if (or (<= #xD800 n #xDFFF) (>= n char-code-limit))
                   (toml-fail in "invalid unicode value escape sequence")
                   (code-char n)))))
      (case c
        (#\b #\Backspace) (#\t #\Tab) (#\n #\Newline) (#\f #\Page) (#\r #\Return)
        (#\" #\") (#\\ #\\)
        (#\u (code 4)) (#\U (code 8))
        (t (toml-fail in "invalid escape sequence"))))))

(defun toml-string (in)
  "A string, in quotes of either kind, one of them or three."
  (let* ((quote (toml-next in))
         (long (and (eql (toml-peek in) quote) (eql (toml-peek in 1) quote)))
         (three (make-string 3 :initial-element quote)))
    (when long
      (toml-next in) (toml-next in)
      ;; (a line's end just after the quotes is not of the string)
      (when (and (eql (toml-peek in) #\Return) (eql (toml-peek in 1) #\Newline)) (toml-next in))
      (when (eql (toml-peek in) #\Newline) (toml-next in)))
    (with-output-to-string (out)
      (loop
        (let ((c (toml-peek in)))
          (cond ((or (null c) (and (not long) (char= c #\Newline)))
                 (toml-fail in "unclosed string"))
                ((and long (toml-ahead-p in three))
                 (incf (toml-pos in) 3)
                 ;; (up to two more quotes are the string's own)
                 (loop repeat 2 while (eql (toml-peek in) quote) do (write-char (toml-next in) out))
                 (return))
                ((and (not long) (char= c quote)) (toml-next in) (return))
                ((and (char= c #\\) (char= quote #\"))
                 (toml-next in)
                 (if (and long (member (toml-peek in) '(#\Newline #\Return #\Space #\Tab)))
                     ;; a `\` at the end of a line: the string goes on at the next word
                     (loop while (member (toml-peek in) '(#\Newline #\Return #\Space #\Tab))
                           do (toml-next in))
                     (write-char (toml-escape in) out)))
                (t (write-char (toml-next in) out))))))))

(defun toml-bare-char-p (c)
  (and c (or (char<= #\a c #\z) (char<= #\A c #\Z) (char<= #\0 c #\9) (find c "_-")) t))

(defun toml-key (in)
  "A key, `a.b.\"c d\"`: a list of its parts."
  (loop
    collect (progn
              (toml-blank in)
              (cond ((member (toml-peek in) '(#\" #\'))
                     (toml-string in))
                    ((toml-bare-char-p (toml-peek in))
                     (coerce (loop while (toml-bare-char-p (toml-peek in)) collect (toml-next in))
                             'string))
                    (t (toml-fail in "invalid key"))))
    while (progn (toml-blank in)
                 (and (eql (toml-peek in) #\.) (toml-next in)))))

(defun toml-scalar (in)
  "A number, a truth value or a date: whatever stands with no quotes."
  (let* ((word (coerce (loop for c = (toml-peek in)
                             while (and c (or (alphanumericp c) (find c "+-._:")))
                             collect (toml-next in))
                       'string))
         (digits (remove #\_ word))
         (start (if (and (plusp (length digits)) (find (char digits 0) "+-")) 1 0))
         (sign (if (and (= start 1) (char= (char digits 0) #\-)) -1 1)))
    (flet ((integer-in (radix from)
             (and (< from (length digits))
                  (every (lambda (c) (digit-char-p c radix)) (subseq digits from))
                  (parse-integer digits :start from :radix radix)))
           (prefixed (prefix) (and (> (length digits) 2) (string= prefix digits :end2 2))))
      (cond ((string= word "true") :true)
            ((string= word "false") :false)
            ((string= word "") (toml-fail in "invalid value"))
            ((prefixed "0x") (or (integer-in 16 2) (toml-fail in "invalid hexadecimal integer")))
            ((prefixed "0o") (or (integer-in 8 2) (toml-fail in "invalid octal integer")))
            ((prefixed "0b") (or (integer-in 2 2) (toml-fail in "invalid binary integer")))
            ((let ((n (integer-in 10 start))) (and n (* sign n))))
            ;; (a date, or a date and a time with a space between: as it is written)
            ((and (digit-char-p (char word 0)) (or (find #\: word) (find #\- word :start 1)))
             (if (and (eql (toml-peek in) #\Space) (let ((c (toml-peek in 1))) (and c (digit-char-p c))))
                 (progn (toml-next in)
                        (format nil "~A ~A" word
                                (coerce (loop for c = (toml-peek in)
                                              while (and c (or (alphanumericp c) (find c "+-.:")))
                                              collect (toml-next in))
                                        'string)))
                 word))
            ((toml-float digits))
            (t (toml-fail in "invalid value `~A`" word))))))

(defun toml-float (digits)
  "The number that DIGITS writes with a point or an exponent, or NIL."
  (let ((*read-default-float-format* 'double-float))
    (and (every (lambda (c) (or (digit-char-p c) (find c "+-.eE"))) digits)
         (cl:some #'digit-char-p digits)
         (let ((value (ignore-errors (let ((*read-eval* nil)) (read-from-string digits)))))
           (and (floatp value) value)))))

(defun toml-value (in)
  (toml-blank in)
  (case (toml-peek in)
    ((nil #\Newline) (toml-fail in "expected a value"))
    ((#\" #\') (toml-string in))
    (#\[
     (toml-next in)
     (let ((values '()))
       (loop
         (toml-space in)
         (when (eql (toml-peek in) #\]) (toml-next in) (return))
         (push (toml-value in) values)
         (toml-space in)
         (case (toml-peek in)
           (#\, (toml-next in))
           (#\])
           (t (toml-fail in "invalid array: expected `]`"))))
       (coerce (nreverse values) 'simple-vector)))
    (#\{
     (toml-next in)
     (let ((table (make-toml-table)))
       (loop
         (toml-space in)
         (when (eql (toml-peek in) #\}) (toml-next in) (return))
         (toml-pair in table)
         (toml-space in)
         (case (toml-peek in)
           (#\, (toml-next in))
           (#\})
           (t (toml-fail in "invalid inline table: expected `}`"))))
       table))
    (t (toml-scalar in))))

(defun toml-table-at (in table path)
  "The table at PATH, a list of keys, under TABLE; made where there is none.
Of an array of tables it is the last."
  (dolist (key path table)
    (let ((next (or (gethash key table)
                    (setf (gethash key table) (make-toml-table)))))
      (setf table (cond ((hash-table-p next) next)
                        ((and (vectorp next) (not (stringp next)) (plusp (length next))
                              (hash-table-p (aref next (1- (length next)))))
                         (aref next (1- (length next))))
                        (t (toml-fail in "`~A` is not a table" key)))))))

(defun toml-pair (in table)
  "`key = value`, put in TABLE."
  (let* ((path (toml-key in))
         (table (toml-table-at in table (butlast path)))
         (key (car (last path))))
    (toml-blank in)
    (unless (eql (toml-peek in) #\=) (toml-fail in "expected `.`, `=`"))
    (toml-next in)
    (when (nth-value 1 (gethash key table)) (toml-fail in "duplicate key `~A`" key))
    (setf (gethash key table) (toml-value in))))

(defun parse-toml (text)
  "The table that TEXT, a document of TOML, is."
  (let* ((in (make-toml-text text))
         (root (make-toml-table))
         (table root)
         (opened '()))                  ; the paths of the `[tables]` so far
    (loop
      (toml-space in)
      (cond ((null (toml-peek in)) (return root))
            ((toml-ahead-p in "[[")
             (incf (toml-pos in) 2)
             (let* ((path (toml-key in))
                    (parent (toml-table-at in root (butlast path)))
                    (key (car (last path)))
                    (before (gethash key parent #())))
               (unless (toml-ahead-p in "]]") (toml-fail in "invalid table header: expected `]]`"))
               (incf (toml-pos in) 2)
               (toml-line-over in)
               (unless (typep before 'simple-vector) (toml-fail in "duplicate key `~A`" key))
               (setf table (make-toml-table)
                     (gethash key parent) (concatenate 'simple-vector before (vector table))
                     opened (remove-if (lambda (other) (eql (mismatch path other) (length path)))
                                       opened))))
            ((eql (toml-peek in) #\[)
             (toml-next in)
             (let ((path (toml-key in)))
               (unless (eql (toml-peek in) #\]) (toml-fail in "invalid table header: expected `.`, `]`"))
               (toml-next in)
               (when (member path opened :test #'equal)
                 (toml-fail in "duplicate key `~A`" (car (last path))))
               (toml-line-over in)
               (push path opened)
               (setf table (toml-table-at in root path))))
            (t (toml-pair in table)
               (toml-line-over in))))))

(defun toml-get (table &rest path)
  "What is at PATH, a list of keys, under TABLE, or NIL."
  (dolist (key path table)
    (setf table (and (hash-table-p table) (gethash key table)))))

(defun toml-pairs (table)
  "What TABLE holds, as ((key . value) ...) in the order of the keys."
  (and (hash-table-p table)
       (sort (loop for key being the hash-keys of table using (hash-value value)
                   collect (cons key value))
             #'string< :key #'car)))
