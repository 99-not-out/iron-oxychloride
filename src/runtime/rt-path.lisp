;;;; rt-path.lisp -- std::path and std::ffi at run time
;;;;
;;;; A Path or a PathBuf is an FS-PATH around its text, kept just as it was
;;;; written: "a//b/" stays "a//b/". What a path means is its components, and
;;;; those are what two paths are compared by: "a//b/" is the same path as
;;;; "a/b", and sorts before "a.b". That is why a path is not simply a string
;;;; here, the way an OsStr or an OsString is: a Vec of them has to sort, and
;;;; a struct that holds one has to compare, as paths.
;;;;
;;;; The paths are Unix's: `/` separates, and nothing else is special.

(in-package :clrust.runtime)

(defstruct (fs-path (:constructor make-fs-path (text)) (:copier nil))
  (text "" :type string))

(defmethod print-object ((path fs-path) stream)
  (if (or *print-escape* *print-readably*)
      (print-unreadable-object (path stream) (format stream "Path ~S" (fs-path-text path)))
      (write-string (fs-path-text path) stream)))

;;; A Component is an enum of Rust's, and its variants are these whatever makes
;;; one (`#[records]`, in src/library/std/path.rs). Those without a field are
;;; keywords; and the prefix is one of Windows's, which no path has here.

(defstruct (component-record (:conc-name component-) (:constructor nil) (:copier nil))
  value)
(defstruct (component-normal (:include component-record) (:constructor make-component-normal (value))
                             (:conc-name component-) (:copier nil)))
(defstruct (component-prefix (:include component-record) (:constructor make-component-prefix (value))
                             (:conc-name component-) (:copier nil)))
(dolist (record '(component-normal component-prefix))
  (setf (get record 'runtime-record) t))

(defun component-text (component)
  "Component::as_os_str: COMPONENT as it is written in a path."
  (case component
    (:root-dir "/")
    (:cur-dir ".")
    (:parent-dir "..")
    (t (component-value component))))

(defun os-text (x)
  "The text of X: a Path or a PathBuf, or what Rust would take for one, which
is a str, a String, an OsStr, an OsString or a Component. Lisp may hand over a
pathname."
  (etypecase x
    (fs-path (fs-path-text x))
    (string x)
    ((or keyword component-record) (component-text x))
    (pathname (namestring x))))

;;; Text of the system's need not be Unicode: it is bytes, and mostly those of
;;; UTF-8. It is a Lisp string here all the same, in which a byte that is part
;;; of no character stands as the code U+DC00 + the byte, U+DC80 to U+DCFF. No
;;; `char` of Rust's has one of those codes, so nothing else is taken for one,
;;; and the bytes come back as they were.

(declaim (inline stray-byte-p))
(defun stray-byte-p (c)
  (<= #xDC80 (char-code c) #xDCFF))

(defun strange-text-p (text)
  "Is TEXT, a string of the system's, not all Unicode?"
  (and (find-if #'stray-byte-p text) t))

(defun os-bytes (text)
  "OsStr::as_bytes: the bytes that TEXT is of, a row of them."
  (if (strange-text-p text)
      (let ((bytes (make-vec (length text))))
        (loop for c across text
              do (if (stray-byte-p c)
                     (vector-push-extend (- (char-code c) #xDC00) bytes)
                     (loop for byte across (utf8-octets (string c))
                           do (vector-push-extend byte bytes))))
        (coerce bytes 'simple-vector))
      (str-bytes text)))

(defun os-from-bytes (bytes)
  "OsString::from_vec: the text of the system's that BYTES are."
  (let ((octets (octets-of bytes)) (text (new-string (length bytes))) (start 0))
    (loop
      (multiple-value-bind (rest where length) (utf8-examine octets start (length octets))
        (when rest
          (push-str text rest)
          (return text))
        (push-str text (utf8-examine octets start where))
        ;; (what is cut short by the end is so many bytes that are no character)
        (let ((end (if length (+ where length) (length octets))))
          (loop for i from where below end
                do (vector-push-extend (code-char (+ #xDC00 (aref octets i))) text))
          (setf start end))))))

(defun os-len (text)
  "OsStr::len: how many bytes TEXT is of."
  (if (strange-text-p text)
      (length (os-bytes text))
      (str-len text)))

(defun os-push (text more)
  "OsString::push. What was cut in the middle of a character may be one again."
  (let ((met (and (plusp (length text)) (plusp (length more))
                  (stray-byte-p (char text (1- (length text))))
                  (stray-byte-p (char more 0)))))
    (push-str text more)
    (when met
      (let ((whole (os-from-bytes (os-bytes text))))
        (setf (fill-pointer text) 0)
        (push-str text whole))))
  nil)

(defun os-to-str (x)
  "OsStr::to_str and Path::to_str: Some, where X is all Unicode."
  (let ((text (os-text x)))
    (if (strange-text-p text) :none (some text))))

(defun os-into-string (text)
  "OsString::into_string: an Err with TEXT itself where it is no String."
  (if (strange-text-p text) (err text) (ok text)))

(defun os-to-string-lossy (x)
  "OsStr::to_string_lossy and Path::to_string_lossy => a Cow."
  (let ((text (os-text x)))
    (if (strange-text-p text)
        (string-from-utf8-lossy (os-bytes text))
        (make-cow-borrowed text))))

(defun shown-os-text (x)
  "What is printed of X, a path that is shown as text is."
  (let ((text (os-text x)))
    (if (strange-text-p text) (utf8-lossy (octets-of (os-bytes text))) text)))

(defun own-text (x)
  "The text of X, for keeping: never the String it was read from, which may
yet grow."
  (coerce (os-text x) 'simple-string))

(defun as-fs-path (x)
  "Path::new: X seen as a path."
  (if (fs-path-p x) x (make-fs-path (os-text x))))

(defun fs-path-from (x)
  "PathBuf::from, and to_path_buf: a path of its own with the text of X."
  (make-fs-path (own-text x)))

;;; ------------------------------------------------------------------
;;; Components

(defun fs-path-parts (text)
  "The components of the path TEXT, each (kind start end): :root for the `/`
it starts with, :cur for a `.` it starts with, :parent for a `..`, :normal
for a name. The empty names of `a//b` and `a/` are not components, and
neither is a `.` anywhere but at the start."
  (let ((n (length text)) (parts '()) (start 0))
    (cond ((zerop n))
          ((char= (char text 0) #\/)
           (push (list :root 0 1) parts)
           (setf start 1))
          ((and (char= (char text 0) #\.) (or (= n 1) (char= (char text 1) #\/)))
           (push (list :cur 0 1) parts)
           (setf start 1)))
    (loop while (< start n)
          do (let* ((end (or (position #\/ text :start start) n))
                    (size (- end start)))
               (cond ((zerop size))
                     ((and (= size 1) (char= (char text start) #\.)))
                     ((and (= size 2) (string= text ".." :start1 start :end1 end))
                      (push (list :parent start end) parts))
                     (t (push (list :normal start end) parts)))
               (setf start (1+ end))))
    (nreverse parts)))

(defun fs-path-components (x)
  "What the path X means: :root, :cur, :parent, and names."
  (let ((text (os-text x)))
    (loop for (kind start end) in (fs-path-parts text)
          collect (if (eq kind :normal) (subseq text start end) kind))))

(defun compare-components (a b)
  "-1, 0 or 1. A path that is the start of another comes first; the root comes
before `.`, that before `..`, and that before any name."
  (flet ((rank (c) (if (stringp c) 3 (position c '(:root :cur :parent)))))
    (loop
      (cond ((and (null a) (null b)) (return 0))
            ((null a) (return -1))
            ((null b) (return 1)))
      (let ((x (pop a)) (y (pop b)))
        (cond ((and (stringp x) (stringp y))
               (cond ((string< x y) (return -1))
                     ((string> x y) (return 1))))
              ((< (rank x) (rank y)) (return -1))
              ((> (rank x) (rank y)) (return 1)))))))

(defun fs-path-equal (a b)
  (equal (fs-path-components a) (fs-path-components b)))

(defun fs-path-ordering (a b)
  (ordering-of (compare-components (fs-path-components a) (fs-path-components b))))

(defun components-between (text parts i j)
  "The iterator of the components of the path TEXT, of whose PARTS those from
I up to J are left. What is left of TEXT is from where the first of them
starts to where the last one ends: see ITER-TEXT-LEFT."
  (declare (type simple-vector parts) (type fixnum i j))
  (flet ((component (at)
           (destructuring-bind (kind start end) (svref parts at)
             (ecase kind
               (:root :root-dir)
               (:cur :cur-dir)
               (:parent :parent-dir)
               (:normal (make-component-normal (subseq text start end)))))))
    (let ((it (make-iter (lambda () (if (< i j) (prog1 (component i) (incf i)) '%done))
                         (lambda () (if (< i j) (component (decf j)) '%done)))))
      (setf (iter-rest it) (lambda ()
                             (if (< i j)
                                 (subseq text (second (svref parts i)) (third (svref parts (1- j))))
                                 ""))
            (iter-fork it) (lambda () (components-between text parts i j)))
      it)))

(defun path-separator-p (c)
  "std::path::is_separator"
  (char= c #\/))

(defun fs-path-component-iter (path)
  "Path::components"
  (let* ((text (os-text path)) (parts (coerce (fs-path-parts text) 'simple-vector)))
    (components-between text parts 0 (length parts))))

(defun components-left (it)
  "Components::as_path: what is left of the path that IT gives the components of."
  (as-fs-path (iter-text-left it)))

;;; RUST-EQUAL, RUST-COMPARE and CLONE-VALUE ask a struct for its own way first
(setf (get 'fs-path 'rust-impls)
      (list :eq 'fs-path-equal :cmp 'fs-path-ordering :clone 'fs-path-from))

;;; ------------------------------------------------------------------
;;; Taking a path apart

(defun parent-end (text)
  "Where the parent of the path TEXT ends in it. NIL if it has none: it is
empty, or the root."
  (let* ((parts (fs-path-parts text))
         (last (car (last parts))))
    (and last
         (not (eq (first last) :root))
         (if (cdr parts) (third (car (last parts 2))) 0))))

(defun fs-path-parent (path)
  (let* ((text (os-text path)) (end (parent-end text)))
    (if end (some (make-fs-path (subseq text 0 end))) :none)))

(defun file-name-bounds (text)
  "(values start end) of the file name in the path TEXT: its last component,
when that is a name. NIL if it ends in `..`, or is the root, or is empty."
  (let ((last (car (last (fs-path-parts text)))))
    (and last (eq (first last) :normal) (values (second last) (third last)))))

(defun split-file-name (name)
  "(values stem extension): NAME before and after its last dot. EXTENSION is
NIL if there is none, which is so of `.profile` as well."
  (let ((dot (position #\. name :from-end t)))
    (if (or (null dot) (zerop dot) (string= name ".."))
        (values name nil)
        (values (subseq name 0 dot) (subseq name (1+ dot))))))

(defun fs-path-file-name (path)
  (let ((text (os-text path)))
    (multiple-value-bind (start end) (file-name-bounds text)
      (if start (some (subseq text start end)) :none))))

(defun fs-path-file-stem (path)
  (let ((name (fs-path-file-name path)))
    (if (some-p name) (some (values (split-file-name (some-value name)))) :none)))

(defun fs-path-extension (path)
  (let* ((name (fs-path-file-name path))
         (extension (and (some-p name) (nth-value 1 (split-file-name (some-value name))))))
    (if extension (some extension) :none)))

(defun fs-path-absolute-p (path)
  (let ((text (os-text path)))
    (and (plusp (length text)) (char= (char text 0) #\/))))

(defun fs-path-starts-with (path base)
  (let ((mine (fs-path-components path)) (theirs (fs-path-components base)))
    (and (<= (length theirs) (length mine))
         (equal theirs (subseq mine 0 (length theirs))))))

(defun fs-path-ends-with (path child)
  (let ((mine (fs-path-components path)) (theirs (fs-path-components child)))
    (and (<= (length theirs) (length mine))
         (equal theirs (last mine (length theirs))))))

(defun fs-path-strip-prefix (path base)
  "Result<&Path, StripPrefixError>: PATH with the components of BASE taken off
the front of it."
  (let* ((text (os-text path))
         (parts (fs-path-parts text))
         (n (length (fs-path-components base))))
    (if (fs-path-starts-with path base)
        (let ((left (nthcdr n parts)))
          (ok (make-fs-path (if left
                                (subseq text (second (first left)) (third (car (last left))))
                                ""))))
        (err :strip-prefix-error))))

(defun fs-path-iter (path)
  "Path::iter: each component as an OsStr."
  (let ((text (os-text path)))
    (both-ends (loop for (kind start end) in (fs-path-parts text)
                     collect (if (eq kind :root) "/" (subseq text start end))))))

(defun fs-path-ancestors (path)
  "Path::ancestors: the path, its parent, the parent of that, and so on."
  (let ((text (os-text path)))
    (list-iter (loop for end = (length text) then (parent-end (subseq text 0 end))
                     while end
                     collect (make-fs-path (subseq text 0 end))))))

;;; ------------------------------------------------------------------
;;; Putting one together

(defun joined-text (base more)
  "BASE with MORE pushed onto it: MORE alone, if it is absolute."
  (cond ((and (plusp (length more)) (char= (char more 0) #\/)) more)
        ((or (zerop (length base)) (char= (char base (1- (length base))) #\/))
         (concatenate 'string base more))
        (t (concatenate 'string base "/" more))))

(defun fs-path-join (path more)
  (make-fs-path (coerce (joined-text (os-text path) (os-text more)) 'simple-string)))

(defun fs-path-push (path more)
  (setf (fs-path-text path) (coerce (joined-text (fs-path-text path) (os-text more)) 'simple-string))
  nil)

(defun fs-path-extend (path parts)
  "PathBuf::extend: each of what PARTS gives is pushed, as `push` pushes it."
  (do-iter (part parts) (fs-path-push path part))
  nil)

(defun iter-collect-path (parts)
  "A PathBuf of the parts that the iterator PARTS gives."
  (let ((path (make-fs-path "")))
    (fs-path-extend path parts)
    path))

(defun os-string-extend (s parts)
  "OsString::extend: the text of each of what PARTS gives is put at the end."
  (do-iter (part parts) (os-push s (os-text part)))
  nil)

(defun iter-collect-os-string (parts)
  "An OsString of the pieces that the iterator PARTS gives."
  (let ((s (new-string)))
    (os-string-extend s parts)
    s))

(defun fs-path-pop (path)
  "PathBuf::pop: cut the path back to its parent. False if it has none."
  (let* ((text (fs-path-text path)) (end (parent-end text)))
    (when end (setf (fs-path-text path) (subseq text 0 end)))
    (and end t)))

(defun fs-path-set-file-name (path name)
  (let ((text (fs-path-text path)))
    (setf (fs-path-text path)
          (coerce (joined-text (if (file-name-bounds text) (subseq text 0 (parent-end text)) text)
                               (os-text name))
                  'simple-string))
    nil))

(defun fs-path-set-extension (path extension)
  "PathBuf::set_extension: false, and nothing done, for a path with no file
name. An empty EXTENSION takes the old one off."
  (let ((text (fs-path-text path)) (extension (os-text extension)))
    (when (find #\/ extension)
      (panic "extension cannot contain path separators: ~S" extension))
    (multiple-value-bind (start end) (file-name-bounds text)
      (and start
           (let ((stem-end (+ start (length (split-file-name (subseq text start end))))))
             (setf (fs-path-text path)
                   (if (zerop (length extension))
                       (subseq text 0 stem-end)
                       (concatenate 'string (subseq text 0 stem-end) "." extension)))
             t)))))

(defun fs-path-with-file-name (path name)
  (let ((new (fs-path-from path)))
    (fs-path-set-file-name new name)
    new))

(defun fs-path-with-extension (path extension)
  (let ((new (fs-path-from path)))
    (fs-path-set-extension new extension)
    new))

;;; ------------------------------------------------------------------
;;; {:?} and {}: see WRITE-DEBUG and DISPLAY-STRING

(defun write-quoted (text stream)
  (write-char #\" stream)
  (loop for c across text
        do (if (stray-byte-p c)
               (format stream "\\x~2,'0X" (- (char-code c) #xDC00))
               (write-escaped c stream #\")))
  (write-char #\" stream))

;;; Text for C, a CStr or a CString, is a row of bytes that are not 0 and the
;;; 0 that ends them. What was given to be one and is not says why in a
;;; C-TEXT-ERROR, whichever of Rust's types of error it is.

(defstruct (c-text-error (:constructor c-text-error (text bytes position)) (:copier nil))
  text                                  ; what it prints as
  bytes                                 ; what was given, or NIL if that was only lent
  position)                             ; where there is a 0, if one is the trouble; or the
                                        ; Utf8Error of bytes that are no text

(defun c-text-not-text (bytes error)
  "CString::into_string, of BYTES that are not UTF-8, as ERROR says."
  (c-text-error "C string contained non-utf8 bytes" bytes error))

(defun c-text-checked (bytes)
  "CStr::from_bytes_with_nul: BYTES, if their only 0 is the last of them."
  (let ((position (position 0 bytes)))
    (cond ((null position)
           (err (c-text-error "data provided is not nul terminated" nil nil)))
          ((= (1+ position) (length bytes)) (ok bytes))
          (t (err (c-text-error (format nil "data provided contains an interior nul byte at ~
                                             byte position ~D"
                                        position)
                                nil position))))))

(defun c-text-until (bytes)
  "CStr::from_bytes_until_nul: BYTES as far as the first 0 of them."
  (let ((position (position 0 bytes)))
    (if position
        (ok (subseq bytes 0 (1+ position)))
        (err (c-text-error "data provided does not contain a nul" nil nil)))))

(defun c-text-of (bytes)
  "CString::new, of a Vec<u8>."
  (let ((position (position 0 bytes)))
    (if position
        (err (c-text-error (format nil "nul byte found in provided data at position: ~D" position)
                           bytes position))
        (ok (c-text-made bytes)))))

(defun c-text-made (bytes)
  "BYTES, which have no 0, with the one that ends them."
  (concatenate 'simple-vector bytes #(0)))

(defun write-c-text (bytes stream indent)
  "The {:?} of a CStr: what is no text of it, and of ASCII what does not print,
as the byte that it is."
  (declare (ignore indent))
  (write-char #\" stream)
  (loop for c across (os-from-bytes (c-text-bytes bytes))
        for code = (char-code c)
        do (cond ((find c "'\"\\") (format stream "\\~C" c))
                 ((<= 32 code 126) (write-char c stream))
                 ((stray-byte-p c) (format stream "\\x~(~2,'0X~)" (- code #xDC00)))
                 ((or (> code 127) (find c '(#\Tab #\Newline #\Return))) (write-escaped c stream #\"))
                 (t (format stream "\\x~(~2,'0X~)" code))))
  (write-char #\" stream))

(setf (get :c-str 'debug-writer) 'write-c-text
      (get :c-string 'debug-writer) 'write-c-text)

(defun c-text-bytes (bytes)
  "BYTES, a CStr or a CString, without the 0."
  (subseq bytes 0 (1- (length bytes))))

(dolist (type '(:nul-error :from-bytes-with-nul-error :from-bytes-until-nul-error
                :into-string-error))
  (setf (get type 'display-text) 'c-text-error-text))

(setf (get :nul-error 'debug-writer)
      (lambda (e stream indent)
        (write-items stream indent "NulError(" ")"
                     (list (cons nil (lambda (stream indent)
                                       (write-debug (c-text-error-position e) :usize stream indent)))
                           (cons nil (lambda (stream indent)
                                       (write-debug (c-text-error-bytes e) '(:vec :u8)
                                                    stream indent))))))
      (get :into-string-error 'debug-writer)
      (lambda (e stream indent)
        (write-items stream indent "IntoStringError" "}"
                     (list (cons "inner" (lambda (stream indent)
                                           (write-c-text (c-text-error-bytes e) stream indent)))
                           (cons "error" (lambda (stream indent)
                                           (write-debug (c-text-error-position e) :utf8-error
                                                        stream indent))))
                     :braces t))
      (get :from-bytes-until-nul-error 'debug-writer)
      (lambda (e stream indent)
        (declare (ignore e))
        (write-items stream indent "FromBytesUntilNulError(" ")"
                     (list (cons nil (lambda (stream indent)
                                       (declare (ignore indent))
                                       (write-string "()" stream))))))
      (get :from-bytes-with-nul-error 'debug-writer)
      (lambda (e stream indent)
        (if (c-text-error-position e)
            (write-items stream indent "InteriorNul" "}"
                         (list (cons "position"
                                     (lambda (stream indent)
                                       (write-debug (c-text-error-position e) :usize stream indent))))
                         :braces t)
            (write-string "NotNulTerminated" stream))))

(dolist (type '(:path :path-buf :path-display :os-str :os-string))
  (setf (get type 'debug-writer)
        (lambda (value stream indent)
          (declare (ignore indent))
          (write-quoted (os-text value) stream))))

(setf (get :path-display 'display-text) 'shown-os-text)

(setf (get :strip-prefix-error 'debug-writer)
      (lambda (value stream indent)
        (declare (ignore value indent))
        (write-string "StripPrefixError(())" stream)))
(setf (get :join-paths-error 'debug-writer)
      (lambda (value stream indent)
        (declare (ignore value))
        (write-items stream indent "JoinPathsError" "}"
                     (list (cons "inner" (lambda (stream indent)
                                           (declare (ignore indent))
                                           (write-string "JoinPathsError" stream))))
                     :braces t))
      (get :join-paths-error 'display-text)
      (lambda (value) (declare (ignore value)) "path segment contains separator `:`"))
(setf (get :strip-prefix-error 'display-text)
      (lambda (value) (declare (ignore value)) "prefix not found"))
