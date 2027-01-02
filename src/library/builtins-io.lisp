;;;; builtins-io.lisp -- more of the standard library: paths, and what is done
;;;; with them: what a call of each function becomes. rt-path.lisp is what the
;;;; code calls.

(in-package :clrust.compiler)

(defparameter *path-likes* '(:str :string :path :path-buf :os-str :os-string)
  "The types that are a path, or part of one, at run time (OS-TEXT gets the text
of any): what a PathBuf and an OsString are made From.")

;;; ------------------------------------------------------------------
;;; Path and PathBuf

;;; What they have is declared in src/library/std/path.rs. Here is what a call
;;; of one becomes, where that is not a call of one of the runtime's.

(defemit "std::path::Path::as_os_str" () (path) `(os-text ,path))
(defemit "std::path::PathBuf::into_os_string" () (path) `(to-string (os-text ,path)))
(defemit ("std::path::Path::display" "std::path::PathBuf::as_path") () (path) path)
(defemit "std::path::Path::is_relative" () (path) `(not (fs-path-absolute-p ,path)))
(defemit "std::path::Path::is_file" () (path) `(path-type-p ,path #'file-type-file-p))
(defemit "std::path::MAIN_SEPARATOR" () () #\/)
(defemit "std::path::MAIN_SEPARATOR_STR" () () "/")
(defemit "std::path::Path::is_dir" () (path) `(path-type-p ,path #'file-type-dir-p))
(defemit "std::path::Path::is_symlink" () (path) `(path-type-p ,path #'file-type-symlink-p nil))
(defemit "std::path::PathBuf::new" () () '(make-fs-path ""))
(defemit "std::path::PathBuf::clear" () (path) `(progn (setf (fs-path-text ,path) "") nil))

;;; ------------------------------------------------------------------
;;; OsStr and OsString: text, as a str and a String are. What they have is
;;; declared in src/library/std/ffi.rs

(defemit "std::ffi::OsStr::is_empty" () (text) `(zerop (length ,text)))
(defemit "std::ffi::OsStr::eq_ignore_ascii_case" () (a b) `(string-equal ,a (os-text ,b)))
(defemit "std::ffi::OsString::as_os_str" () (text) text)
(defemit ("std::ffi::CStr::from_bytes_with_nul_unchecked" "std::ffi::CStr::to_bytes_with_nul"
          "std::ffi::CString::as_c_str" "std::ffi::CString::as_bytes_with_nul")
    () (bytes)
  bytes)
(defemit "std::ffi::OsString::push" () (text more) `(os-push ,text (os-text ,more)))
(defemit "std::os::unix::ffi::OsStringExt::into_vec" () (text) `(vec-from (os-bytes ,text)))
(defemit "std::ffi::OsString::clear" () (text) `(progn (setf (fill-pointer ,text) 0) nil))

;;; ------------------------------------------------------------------
;;; std::io: what is read from, and what is written to
;;;
;;; At run time a reader is a Lisp stream (a File, stdin), a BYTE-READER (a
;;; Cursor, or bytes handed over to be read), or a locative to a `&[u8]`,
;;; which reading moves along. A writer is a Lisp stream, a Vec<u8>, or a
;;; BYTE-READER around one. A BufReader or a BufWriter is the very thing it
;;; was made around: nothing is held back here, so there is nothing to buffer.
;;; A `dyn Read` is likewise the reader itself. rt-io.lisp does the reading.

(defun io-result-type (ty) (list :result ty :io-error))

(defun byte-type-p (ty) (eq (prune ty) :u8))

(defun settle-bytes (ty)
  "A value of the type TY is about to be read from or written to. Whatever
it holds that is not known yet is bytes: the Vec::new() of
BufWriter::new(Vec::new()) is a Vec<u8>. Returns TY."
  (let ((inner (prune ty)))
    (case (type-head inner)
      ((:vec :slice :array)
       (let ((element (prune (second inner))))
         (when (tv-p element) (unify element :u8))))
      (:ref (settle-bytes (third inner)))
      ((:box :std) (settle-bytes (car (last inner))))))
  ty)

(defun byte-slice-ref-p (ty)
  "Is TY `&[u8]`? Rust reads from one by moving it along."
  (let ((ty (prune ty)))
    (and (ref-type-p ty)
         (not (second ty))
         (eq (type-head (prune (third ty))) :slice)
         (byte-type-p (second (prune (third ty)))))))

(defun byte-room-ref-p (ty)
  "Is TY `&mut [u8]`? Rust writes into one by moving it along."
  (let ((ty (prune ty)))
    (and (ref-type-p ty)
         (second ty)
         (byte-slice-ref-p (list :ref nil (third ty))))))

(defun lends-byte-room-p (ty)
  "Is TY `&mut [u8]`, or a `&mut` to one, however many times over?"
  (loop for at = (prune ty) then (prune (third at))
        while (and (ref-type-p at) (second at))
        thereis (byte-room-ref-p at)))

(defparameter *io-traits* '("Read" "BufRead" "Write" "Seek"))

(defun io-traits-of (ty)
  "Which of Read, BufRead, Write and Seek the type TY implements: their names."
  (let ((ty (prune ty)))
    (and (not (tv-p ty))
         (loop for name in *io-traits*
               when (implements-p ty (std-trait name)) collect name))))

(defun io-object-type-p (ty)
  "Is TY a `dyn Read`, a `dyn Write` or the like: a trait object that is, at
run time, the reader or the writer itself?"
  (let ((ty (prune ty)))
    (and (eq (type-head ty) :dyn)
         (every (lambda (sym)
                  (let ((trait (get sym 'trait)))
                    (and trait (trait-std trait)
                         (member (trait-known-as trait) *io-traits* :test #'string=))))
                (second ty)))))

(defun io-core (ty)
  "What a reader or a writer of the type TY comes down to, with the
references and the buffers around it taken off."
  (let ((ty (prune ty)))
    (cond ((ref-type-p ty) (io-core (third ty)))
          ((and (eq (type-head ty) :std) (member (second ty) '(buf-reader buf-writer take)))
           (io-core (third ty)))
          (t ty))))

(defun lent-io-p (actual)
  "Is a value of the type ACTUAL, made a `dyn Read` or a `dyn Write`, one that
the trait object has only borrowed, and that would be dropped if it were taken
for the trait object's own? A `&mut Tap` is, where a Tap needs dropping."
  (and (drops-in-use-p)
       (null (drop-descriptor actual))
       (needs-drop-p (io-core actual))))

(defun placed-form (form actual)
  "FORM computes a value of the type ACTUAL, or what it is lent by. Where that
is an enum of the program's, which cannot be told by itself and is changed
where it is: a form of it, or of its place, in a DYN-BOX, which has its type
with it (OWN-FUNCTION, in rt-format.lisp). NIL of anything else."
  (multiple-value-bind (form type lent) (behind-form form actual t)
    (and (eq (type-head type) :adt) (not (struct-type-p type)) (not (library-symbol-p (second type)))
         (dyn-form form type (not lent)))))

(defun io-object-form (form actual)
  "FORM computes a value of the type ACTUAL, which is to be read from or
written to. Bytes handed over to be read need their place in them kept; a
reader that is only lent is marked as that (LEND, in rt-io.lisp); anything
else is ready as it is."
  (cond ((byte-slice-ref-p actual) `(make-byte-reader ,form))
        ((byte-room-ref-p actual) (writer-form form actual))
        ((placed-form form actual))
        ((lent-io-p actual) `(lend ,form))
        (t form)))

(defun reader-form (form actual)
  "FORM computes a reader of the type ACTUAL that a function takes whole: a
form of what is read, behind whatever it is lent by (BEHIND-FORM)."
  (cond ((byte-slice-ref-p actual) `(make-byte-reader ,form))
        ((placed-form form actual))
        (t (values (behind-form form actual)))))

(defun writer-form (form actual)
  "FORM computes a writer of the type ACTUAL that a function takes whole: a
form of what is written to, behind whatever it is lent by (BEHIND-FORM). A
`&mut [u8]` is given a place, where the room that is left in it is put."
  (if (byte-room-ref-p actual)
      (let ((room (gensym "ROOM")))
        `(let ((,room ,form)) (locative ,room)))
      (or (placed-form form actual) (values (behind-form form actual)))))

(defun cannot-write-error (node ty)
  "The error that rustc reports of NODE, which is of the type TY and was
given to `write!` to be written into, where nothing in Rust writes into such
a type: E0599, of the `write_fmt` that the macro calls on it. NIL where the
table has an impl of `Write` for TY, or TY a `write_fmt` of its own."
  (let ((trait (std-trait "Write"))
        (known (prune ty)))
    (when (and (eq (implements known trait) :no)
               (not (own-member-p (peel known) "write_fmt")))
      (let ((said (type-said known)))
        (if (find-if (lambda (impl) (heading-fits-p impl known nil)) (trait-impls trait))
            ;; a `&mut` of what is not written into: there is an impl, and it
            ;; asks what the type has not got
            (loc-error (expr-start node)
                       (format nil "the method `write_fmt` exists for ~A `~A`, but its trait bounds were not satisfied"
                               (type-kind-word known) said)
                       :code "E0599"
                       :label (format nil "method cannot be called on `~A` due to unsatisfied trait bounds"
                                      said)
                       :notes (list (list (format nil "the following trait bounds were not satisfied:~%~A"
                                                  (unmet-bound-said known trait nil)))))
            (loc-error (expr-start node)
                       (format nil "cannot write into `~A`" said)
                       :code "E0599"
                       :label (format nil "method not found in `~A`" said)
                       :notes (list (list "must implement `io::Write`, `fmt::Write`, or have a `write_fmt` method"))))))))

(defun check-error-payload (arg)
  "ARG is what an io::Error is made from: a message, or another error. That
is `impl Into<Box<dyn Error + Send + Sync>>`."
  (let* ((actual (check-expr arg))
         (boxed (list :box (trait-object-type (std-trait "Error"))))
         (conversion (find-conversion actual boxed)))
    (cond (conversion (setf (info arg :coerce) (list :into conversion boxed)))
          (t
           ;; (the box that rustc names is of an error that can be sent to
           ;; another thread, which no type here says)
           (let ((said (type-said actual))
                 (box "Box<(dyn std::error::Error + Send + Sync + 'static)>"))
             (say-kept
              (loc-error (expr-start arg)
                         (format nil "the trait bound `~A: Into<~A>` is not satisfied" said box)
                         :code "E0277"
                         :label (format nil "the trait `std::error::Error` is not implemented for `~A`"
                                        said)
                         :notes (list (list (format nil "required for `~A` to implement `From<~A>`"
                                                    box said))
                                      (list (format nil "required for `~A` to implement `Into<~A>`"
                                                    said box))))))))))

;;; What Read, BufRead and Write give is declared in src/library/std/io.rs.
;;; Most of it is a function of the runtime's, which finds what to do by what
;;; the reader or the writer is: a struct of the program's own that implements
;;; one of the traits is read from by its `read` and written to by its `write`.

(defun taken-reader-form (function reader type &rest arguments)
  "A call of FUNCTION, of rt-io.lisp, which takes the reader of the form
READER whole, a value of the type TYPE, and gives an iterator over what is
read from it. The reader is the iterator's from then on, to drop: FUNCTION is
told how, after ARGUMENTS, where there is something to do."
  (let ((how (drop-descriptor type)))
    `(,function ,(reader-form reader type) ,@arguments ,@(and how `(',how)))))

(defemit "std::io::Read::bytes" ((type "Self")) (reader) (taken-reader-form 'io-bytes reader type))
(defemit "std::io::BufRead::lines" ((type "Self")) (reader)
  (taken-reader-form 'io-lines reader type))
(defemit "std::io::BufRead::split" ((type "Self")) (reader end)
  (taken-reader-form 'io-split reader type end))
(defemit ("std::io::Read::by_ref" "std::io::Write::by_ref") () (it) it)
(defemit "std::io::Read::chain" ((type "Self") (after "R")) (reader next)
  (let ((chain (library-type-at '("std" "io" "Chain"))))
    `(,(adt-ctor (adt-of (list :adt (adt-sym chain) type after))) ,reader ,next nil)))
(defemit "std::io::Read::take" ((type "Self")) (reader limit)
  `(make-limited ,(reader-form reader type) ,limit))

;;; What the types of std::io and std::fs have of their own is declared in
;;; src/library/std/io.rs and fs.rs. Here is what a call of one becomes,
;;; where that is not a call of one of the runtime's.

(defemit "std::io::stdin" () () '**stdin**)
(defemit "std::io::stdout" () () '**stdout**)
;; (this is what it is at run time)
(defemit "std::io::empty" () () '(make-nothing-to-read))
(defemit "std::io::sink" () () :sink)
(defemit "std::io::stderr" () () '**stderr**)

(defemit "std::io::copy" ((from "R") (to "W")) (reader writer)
  (flet ((behind (form type)
           (let ((lent (list :ref t type)))
             (or (placed-form form lent) (values (behind-form form lent))))))
    `(io-copy ,(behind reader from) ,(behind writer to))))
(defemit "std::io::read_to_string" ((from "R")) (reader)
  ;; (the reader is its own, and is dropped when it has been read)
  (if (needs-drop-p from)
      (let ((all (gensym "READER")))
        `(let ((,all ,reader))
           (prog1 (io-read-all-text ,(or (placed-form all (list :ref nil from)) all))
             ,(drop-form all from))))
      `(io-read-all-text ,(reader-form reader from))))

(defemit "std::io::Error::downcast" ((ty "E")) (e) `(io-error-downcast ,e ,(type-behind ty)))
(defemit "std::io::Error::other" () (cause) `(io-error-custom :other ,cause))
(defemit "std::io::Error::last_os_error" () () '(os-error (sb-alien:get-errno)))

(defemit "std::io::BufReader::new" ((from "R")) (reader)
  `(buffer-reader 8192 ,(reader-form reader from)))
(defemit "std::io::BufReader::with_capacity" ((from "R")) (capacity reader)
  `(buffer-reader ,capacity ,(reader-form reader from)))
(defemit "std::io::BufWriter::new" ((to "W")) (writer) (writer-form writer to))
(defemit "std::io::BufWriter::with_capacity" ((to "W")) (capacity writer)
  `(progn ,capacity ,(writer-form writer to)))

(defun lent-inside (form inner what)
  "FORM is what a buffer or a Cursor was made around, a value of the type
INNER, which WHAT, the name of a function, lends to be changed."
  (cond ((container-type-p inner) form)
        ((and (not (ref-type-p (prune inner))) (placed-form form inner)) `(dyn-receiver ,form t))
        (t (not-carried-out (format nil "`~A` of a `~A`" what (type-string inner))))))

(defun from-within (form inner)
  "FORM is what a buffer was made around, as READER-FORM or WRITER-FORM has it:
a form of that as a value of the type INNER."
  (cond ((not (placed-form form inner)) form)
        ((ref-type-p (prune inner)) `(dyn-box-value ,form))
        (t `(dyn-receiver ,form nil))))

(defun reader-behind (reader inner what)
  "What the BufReader READER was made around, a value of the type INNER. One
that was made around bytes has moved along them, and has them no longer."
  (if (byte-slice-ref-p inner)
      (not-carried-out (format nil "`BufReader::~A` of a `~A`" what (type-string inner)))
      `(reader-inner ,reader)))

(defemit "std::io::BufReader::get_ref" ((inner "R")) (reader)
  (from-within (reader-behind reader inner "get_ref") inner))
(defemit "std::io::BufReader::into_inner" ((inner "R")) (reader)
  (from-within (reader-behind reader inner "into_inner") inner))
(defemit "std::io::BufReader::get_mut" ((inner "R")) (reader)
  (lent-inside (reader-behind reader inner "get_mut") inner "BufReader::get_mut"))

(defemit ("std::io::Take::into_inner" "std::io::Take::get_ref") ((inner "T")) (it)
  (from-within `(limited-from ,it) inner))
(defemit "std::io::Take::get_mut" ((inner "T")) (it)
  (lent-inside `(limited-from ,it) inner "Take::get_mut"))

(defun writer-behind (writer inner)
  "What the BufWriter WRITER was made around, a value of the type INNER."
  (if (byte-room-ref-p inner) `(loc-value ,writer) (from-within writer inner)))

(defemit "std::io::BufWriter::get_ref" ((inner "W")) (writer) (writer-behind writer inner))
(defemit "std::io::BufWriter::into_inner" ((inner "W")) (writer)
  `(ok ,(writer-behind writer inner)))
(defemit "std::io::BufWriter::get_mut" ((inner "W")) (writer)
  ;; (the place that a `&mut [u8]` was given is the `&mut` to it)
  (if (byte-room-ref-p inner) writer (lent-inside writer inner "BufWriter::get_mut")))
(defemit "std::io::Cursor::new" ((inner "T")) (it)
  ;; (what a `&mut [u8]` is of may be a whole Vec, which is not to grow)
  `(make-cursor ,(if (byte-room-ref-p inner) `(slice ,it 0 nil) it)))
(defemit "std::io::Cursor::get_mut" ((inner "T")) (cursor)
  (lent-inside `(cursor-inner ,cursor) inner "Cursor::get_mut"))
(defemit "std::io::Cursor::set_position" () (cursor to)
  `(progn (setf (byte-reader-pos ,cursor) ,to) nil))

(defmacro defoption (name accessor)
  "What a call becomes of the method NAME of OpenOptions: ACCESSOR has
whether that is wanted, and the options are given back."
  `(defemit ,(format nil "std::fs::OpenOptions::~A" name) () (options on)
     `(let ((o ,options)) (setf (,',accessor o) ,on) o)))

;;; A row of bytes that is one of several to be written, or read, at once. It
;;; is that row (PIN-INNER).

(defemit ("std::io::IoSlice::new" "std::io::IoSliceMut::new") () (row) row)
(defemit ("std::io::IoSlice::advance" "std::io::IoSliceMut::advance") () (row count)
  `(row-advance ,row ,count))

(defoption "read" open-options-read)
(defoption "write" open-options-write)
(defoption "append" open-options-append)
(defoption "truncate" open-options-truncate)
(defoption "create" open-options-create)
(defoption "create_new" open-options-create-new)

(defemit "std::fs::Metadata::is_file" () (m) `(file-type-file-p (fs-meta-file-type ,m)))
(defemit "std::fs::Metadata::is_dir" () (m) `(file-type-dir-p (fs-meta-file-type ,m)))
(defemit "std::fs::Metadata::is_symlink" () (m) `(file-type-symlink-p (fs-meta-file-type ,m)))
(defemit "std::fs::Metadata::modified" () (m) `(fs-meta-when ,m #'fs-meta-modified))
(defemit "std::fs::Metadata::accessed" () (m) `(fs-meta-when ,m #'fs-meta-accessed))
(defemit "std::fs::Metadata::created" () (m) `(fs-meta-when ,m #'fs-meta-created))

(defmacro defunixfact (trait name form)
  "What a call becomes of NAME, a method of TRAIT, one of the traits by which
Rust has more of a file on Unix: FORM, of IT, which is what it is called on."
  `(defemit ,(format nil "std::os::unix::fs::~A::~A" trait name) () (it) ,form))

(defunixfact "MetadataExt" "atime" `(seconds-of (fs-meta-accessed ,it)))
(defunixfact "MetadataExt" "atime_nsec" `(nanos-of (fs-meta-accessed ,it)))
(defunixfact "MetadataExt" "mtime" `(seconds-of (fs-meta-modified ,it)))
(defunixfact "MetadataExt" "mtime_nsec" `(nanos-of (fs-meta-modified ,it)))
(defunixfact "MetadataExt" "ctime" `(seconds-of (fs-meta-changed ,it)))
(defunixfact "MetadataExt" "ctime_nsec" `(nanos-of (fs-meta-changed ,it)))
(defunixfact "FileTypeExt" "is_fifo" `(file-type-of-p ,it :fifo))
(defunixfact "FileTypeExt" "is_socket" `(file-type-of-p ,it :socket))
(defunixfact "FileTypeExt" "is_char_device" `(file-type-of-p ,it :char-device))
(defunixfact "FileTypeExt" "is_block_device" `(file-type-of-p ,it :block-device))
(defunixfact "DirEntryExt" "ino" `(dir-entry-ino ,it))

;;; (what is lent of something open is that, and of a number the number)
(defemit ("std::os::fd::AsFd::as_fd" "std::os::fd::BorrowedFd::borrow_raw") () (it) it)
;;; (a RawFd is a number, and made from one it is that)
(defemit "std::os::fd::FromRawFd::from_raw_fd" ((self "Self")) (fd)
  (if (eq self :i32) fd `(file-from-fd ,fd)))

(defemit "std::fs::DirEntry::file_name" () (entry) `(to-string (dir-entry-name ,entry)))
(defemit "std::fs::DirEntry::metadata" () (entry) `(fs-symlink-metadata (dir-entry-path ,entry)))
(defemit "std::fs::DirEntry::file_type" () (entry) `(fs-file-type (dir-entry-path ,entry)))

(defun io-iterator-type (name module arity)
  "The standard library's own names for what reading yields: io::Lines<B>,
fs::ReadDir. ARITY checks how many type arguments were written."
  (flet ((yields (ty n) (funcall arity n) (list :iter (io-result-type ty))))
    (if (equal module "io")
        (string-case name
          ("Lines" (yields :string 1))
          ("Split" (yields (list :vec :u8) 1))
          ("Bytes" (yields :u8 1)))
        (string-case name
          ("ReadDir" (yields :dir-entry 0))))))
