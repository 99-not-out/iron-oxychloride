;;;; rt-hash.lisp -- hashing, and HashMap and HashSet at run time
;;;;
;;;; A HashMap is a Lisp hash table, and a HashSet is one that holds each of
;;;; its elements under itself. A table finds a key by what `==` and `hash`
;;;; are for the type of its keys (docs/adr/0022). Where that type is all the
;;;; library's, they are RUST-EQUAL and RUST-HASH, which go by the value; and
;;;; a set's test goes by another name, RUST-SET-EQUAL, so that a set can be
;;;; told from a map that happens to hold a value under itself (HASH-SET-P).
;;;; Where the type has functions of its own, the table is made with them,
;;;; and its test is a KEY-TEST, which says the rest. GETHASH, MAPHASH and
;;;; HASH-TABLE-COUNT work on all of them from Lisp.
;;;;
;;;; Rust hands out the entries of a map in an order that is different each
;;;; time a program runs. Here they come in the order they went in, until
;;;; something is taken out. A program must not count on either.

(in-package :clrust.runtime)

;;; ------------------------------------------------------------------
;;; DefaultHasher
;;;
;;; The `hash` of a type feeds a hasher bytes, and `finish` makes a number of
;;; all that it was fed. The library's own hasher makes it as Rust's
;;; `DefaultHasher::new()` does, by SipHash-1-3 with a key of nothing: so the
;;; number is the one that the program prints under rustc, where it was fed
;;; the same bytes, and that is for the type to see to (gen-hash.lisp). A
;;; hasher of the program's comes to the same functions, HASHER-WRITE-INT and
;;; the rest, and is handed on from there: see OWN-HASHER-WRITE.
;;;
;;; The bytes are taken eight at a time, as one word of 64 bits with the
;;; first byte lowest. Those that do not make a word yet wait in TAIL.

(deftype hash-word () '(unsigned-byte 64))

(defstruct (default-hasher (:constructor make-default-hasher ())
                           (:copier copy-default-hasher))
  (v0 #x736f6d6570736575 :type hash-word)
  (v1 #x646f72616e646f6d :type hash-word)
  (v2 #x6c7967656e657261 :type hash-word)
  (v3 #x7465646279746573 :type hash-word)
  (tail 0 :type hash-word)              ; the bytes that wait, the first lowest
  (ntail 0 :type (integer 0 7))         ; how many of them there are
  (length 0 :type hash-word))           ; how many bytes there have been in all

(defmacro hash-word+ (a b)
  `(logand #xFFFFFFFFFFFFFFFF (+ ,a ,b)))

(defmacro hash-word-turned (x by)
  "The word X with its bits moved BY places up, those that fall off the top
coming back in at the bottom."
  `(logior (logand #xFFFFFFFFFFFFFFFF (ash ,x ,by)) (ash ,x ,(- by 64))))

(defmacro sip-round (v0 v1 v2 v3)
  "One round of SipHash over the four words that the variables hold."
  `(setf ,v0 (hash-word+ ,v0 ,v1) ,v1 (hash-word-turned ,v1 13) ,v1 (logxor ,v1 ,v0)
         ,v0 (hash-word-turned ,v0 32)
         ,v2 (hash-word+ ,v2 ,v3) ,v3 (hash-word-turned ,v3 16) ,v3 (logxor ,v3 ,v2)
         ,v0 (hash-word+ ,v0 ,v3) ,v3 (hash-word-turned ,v3 21) ,v3 (logxor ,v3 ,v0)
         ,v2 (hash-word+ ,v2 ,v1) ,v1 (hash-word-turned ,v1 17) ,v1 (logxor ,v1 ,v2)
         ,v2 (hash-word-turned ,v2 32)))

(declaim (inline hasher-word %hasher-finish))

(defun hasher-word (state word)
  "WORD, which is eight bytes, goes into the hasher STATE."
  (declare (type default-hasher state) (type hash-word word) (optimize speed))
  (let ((v0 (default-hasher-v0 state)) (v1 (default-hasher-v1 state))
        (v2 (default-hasher-v2 state)) (v3 (logxor (default-hasher-v3 state) word)))
    (declare (type hash-word v0 v1 v2 v3))
    (sip-round v0 v1 v2 v3)
    (setf (default-hasher-v0 state) (logxor v0 word) (default-hasher-v1 state) v1
          (default-hasher-v2 state) v2 (default-hasher-v3 state) v3)
    nil))

(defun %hasher-finish (state)
  (declare (type default-hasher state) (optimize speed))
  (let* ((last (logior (ash (logand (default-hasher-length state) #xFF) 56)
                       (default-hasher-tail state)))
         (v0 (default-hasher-v0 state)) (v1 (default-hasher-v1 state))
         (v2 (default-hasher-v2 state)) (v3 (logxor (default-hasher-v3 state) last)))
    (declare (type hash-word last v0 v1 v2 v3))
    (sip-round v0 v1 v2 v3)
    (setf v0 (logxor v0 last)
          v2 (logxor v2 #xFF))
    (sip-round v0 v1 v2 v3)
    (sip-round v0 v1 v2 v3)
    (sip-round v0 v1 v2 v3)
    (logxor v0 v1 v2 v3)))

(defun hasher-finish (state)
  "`finish`: the number that all the bytes so far make. The hasher is as it
was, and may be fed more."
  (if (default-hasher-p state)
      (%hasher-finish state)
      (let ((hasher (own-hasher state)))
        (funcall (own-hasher-method hasher :hasher-finish) hasher))))

(defun hasher-code (state)
  "What HASHER-FINISH gives, as much of it as a hash table takes for a code."
  (declare (optimize speed))
  (logand (%hasher-finish state) most-positive-fixnum))

;;; A hasher of the program's own is a struct or an enum with an `impl
;;; Hasher`, whose functions REGISTER-IMPL has: `finish` as :HASHER-FINISH,
;;; `write` as :HASHER-WRITE, and as :WRITE-U8 and so on those that it has of
;;; the others. Which of them it is asked, and with how much at a time, is
;;; what rustc's library asks: a hasher may well take four bytes at once for
;;; something else than one byte four times.

(defun own-hasher (state)
  "The hasher that STATE lends, which is not the library's own: STATE itself,
or what is behind it where that is lent as a place, as an enum is."
  (loop while (loc-p state) do (setf state (loc-value state)))
  state)

(defun own-hasher-lent (state)
  "The `&mut` to the hasher that STATE lends, as its functions take it."
  (loop while (and (loc-p state) (loc-p (loc-value state))) do (setf state (loc-value state)))
  state)

(defun own-hasher-method (hasher key)
  (or (impl-of hasher key)
      (error "~S is no hasher, or its `impl Hasher` has no ~(~A~)" hasher key)))

(defun own-hasher-write (state value bytes method)
  "The number VALUE, of BYTES bytes, goes into STATE, a hasher of the
program's, by METHOD, `:write-i32` for a `write_i32`: or, where it has none of
its own, by what the trait does for it, which is to write the same bytes as an
integer that has no sign, and those as bytes."
  (let ((own (impl-of (own-hasher state) method))
        (plain (getf '(:write-i8 :write-u8 :write-i16 :write-u16 :write-i32 :write-u32
                       :write-i64 :write-u64 :write-i128 :write-u128 :write-isize :write-usize)
                     method)))
    (cond (own (funcall own (own-hasher-lent state) value))
          (plain (own-hasher-write state (ldb (byte (* 8 bytes) 0) value) bytes plain))
          (t (hasher-write-bytes state (int-to-bytes value bytes nil))))
    nil))

(defmacro hasher-feed (state value type)
  "The number VALUE of the Rust type TYPE, `:i32`, goes into the hasher STATE,
as by its `write_i32`."
  (let ((bytes (ecase type
                 ((:u8 :i8) 1) ((:u16 :i16) 2) ((:u32 :i32) 4)
                 ((:u64 :i64 :usize :isize) 8) ((:u128 :i128) 16)))
        (method (intern (format nil "WRITE-~A" type) :keyword)))
    (if (= bytes 16)
        `(hasher-write-wide ,state ,value ,method)
        `(hasher-write-int ,state ,value ,bytes ,method))))

(declaim (inline default-hasher-write-int))
(defun default-hasher-write-int (state value bytes)
  "HASHER-WRITE-INT, for the library's own hasher. A number that is below
nothing goes in as its two's complement."
  (declare (type default-hasher state) (type integer value) (type (integer 1 8) bytes)
           (optimize speed))
  (let* ((whole (if (typep value 'fixnum)
                    (logand value #xFFFFFFFFFFFFFFFF)
                    (ldb (byte 64 0) value)))
         (word (if (= bytes 8) whole (logand whole (1- (ash 1 (* 8 bytes))))))
         (held (default-hasher-ntail state))
         (all (+ held bytes))
         (joined (logior (default-hasher-tail state)
                         (logand #xFFFFFFFFFFFFFFFF (ash word (* 8 held))))))
    (declare (type hash-word whole word joined))
    (setf (default-hasher-length state) (hash-word+ (default-hasher-length state) bytes))
    (cond ((< all 8)
           (setf (default-hasher-tail state) joined
                 (default-hasher-ntail state) all))
          (t (hasher-word state joined)
             (setf (default-hasher-ntail state) (- all 8)
                   (default-hasher-tail state)
                   (if (zerop held) 0 (ash word (* -8 (- 8 held)))))))
    nil))

(defun hasher-write-int (state value bytes method)
  "The integer VALUE goes into the hasher STATE as BYTES bytes, the lowest
first: what `write_u8`, `write_i32` and the others do, METHOD saying which
this is, and so what the `hash` of an integer does."
  (if (default-hasher-p state)
      (default-hasher-write-int state value bytes)
      (own-hasher-write state value bytes method)))

(defun hasher-write-wide (state value method)
  "An integer of 128 bits goes into the hasher STATE: sixteen bytes."
  (declare (notinline default-hasher-write-int))
  (cond ((default-hasher-p state)
         (default-hasher-write-int state (ldb (byte 64 0) value) 8)
         (default-hasher-write-int state (ldb (byte 64 64) value) 8))
        (t (own-hasher-write state value 16 method))))

(defun hasher-write-bytes (state bytes)
  "`write`: each of BYTES goes into the hasher STATE."
  (if (default-hasher-p state)
      (map nil (lambda (byte) (default-hasher-write-int state byte 1)) bytes)
      (funcall (own-hasher-method (own-hasher state) :hasher-write) (own-hasher-lent state) bytes))
  nil)

(defun hasher-write-text (state text)
  "The bytes of TEXT, as UTF-8 has it, go into the hasher STATE. => how many
they were."
  (declare (type string text) (notinline default-hasher-write-int))
  (if (default-hasher-p state)
      (let ((count 0))
        (declare (type fixnum count))
        (loop for char across text
              for code = (char-code char)
              do (flet ((put (bytes value)
                          (default-hasher-write-int state value bytes)
                          (incf count bytes))
                        (more (shift) (logior #x80 (logand (ash code shift) #x3F))))
                   (cond ((< code #x80) (put 1 code))
                         ((< code #x800)
                          (put 2 (logior #xC0 (ash code -6) (ash (more 0) 8))))
                         ((< code #x10000)
                          (put 3 (logior #xE0 (ash code -12) (ash (more -6) 8)
                                         (ash (more 0) 16))))
                         (t (put 4 (logior #xF0 (ash code -18) (ash (more -12) 8)
                                           (ash (more -6) 16) (ash (more 0) 24)))))))
        count)
      (let ((bytes (str-bytes text)))
        (hasher-write-bytes state bytes)
        (length bytes))))

(defun hasher-write-str (state text)
  "What the `hash` of a str or a String feeds the hasher STATE: its bytes,
and one more that no text has, so that \"ab\" and then \"c\" are not \"a\" and
then \"bc\"."
  (hasher-write-text state text)
  (hasher-feed state #xFF :u8))

(defun text-size (text)
  "How many bytes TEXT is, as UTF-8 has it."
  (declare (type string text))
  (loop for char across text
        sum (let ((code (char-code char)))
              (cond ((< code #x80) 1) ((< code #x800) 2) ((< code #x10000) 3) (t 4)))))

(defun hasher-write-os-str (state text)
  "What the `hash` of an OsStr or an OsString feeds the hasher STATE: how
many bytes it is, and then the bytes, as a row of bytes would."
  (cond ((strange-text-p text)
         (let ((bytes (os-bytes text)))
           (hasher-feed state (length bytes) :usize)
           (hasher-write-bytes state bytes)))
        (t (hasher-feed state (text-size text) :usize)
           (hasher-write-text state text)))
  nil)

(defun hasher-write-duration (state nanos)
  "What the `hash` of a Duration feeds the hasher STATE: its whole seconds,
and what is left over. A SystemTime feeds the same, of the time since the
epoch: for one before it, the seconds are below nothing and the rest is not."
  (multiple-value-bind (secs rest) (floor nanos 1000000000)
    (if (minusp secs)
        (hasher-feed state secs :i64)
        (hasher-feed state secs :u64))
    (hasher-feed state rest :u32)))

(defun hash-code (hash x)
  "A hash code for X, by HASH: the `hash` of its type, which feeds a hasher
that it is handed after X. (A function, or the name of one.)"
  (let ((state (make-default-hasher)))
    (declare (dynamic-extent state))
    (funcall hash x state)
    (hasher-code state)))

(defun hash-code-by (hash x state)
  "The same by the hasher STATE, which was made for this and may be of the
program's own."
  (funcall hash x state)
  (logand (hasher-finish state) most-positive-fixnum))

;;; {:?} and clone()

(setf (get :default-hasher 'debug-writer)
      (lambda (state stream indent)
        (flet ((number (label value)
                 (cons label (lambda (stream indent)
                               (declare (ignore indent))
                               (format stream "~D" value))))
               (inside (name items)
                 (lambda (stream indent)
                   (write-items stream indent name "}" items :braces t))))
          (write-items
           stream indent "DefaultHasher(" ")"
           (list
            (cons nil
                  (inside
                   "SipHasher13"
                   (list
                    (cons "hasher"
                          (inside
                           "Hasher"
                           (list (number "k0" 0)
                                 (number "k1" 0)
                                 (number "length" (default-hasher-length state))
                                 (cons "state"
                                       (inside "State"
                                               (list (number "v0" (default-hasher-v0 state))
                                                     (number "v2" (default-hasher-v2 state))
                                                     (number "v1" (default-hasher-v1 state))
                                                     (number "v3" (default-hasher-v3 state)))))
                                 (number "tail" (default-hasher-tail state))
                                 (number "ntail" (default-hasher-ntail state))
                                 (cons "_marker"
                                       (lambda (stream indent)
                                         (declare (ignore indent))
                                         (write-string
                                          "PhantomData<core::hash::sip::Sip13Rounds>"
                                          stream)))))))))))))
      (get 'default-hasher 'rust-impls) (list :clone 'copy-default-hasher)
      (get :random-state 'debug-writer)
      (lambda (state stream indent)
        (declare (ignore state indent))
        (write-string "RandomState { .. }" stream))
      (get 'build-hasher-default 'debug-writer)
      (lambda (state type stream indent)
        (declare (ignore state type indent))
        (write-string "BuildHasherDefault" stream)))

;;; ------------------------------------------------------------------
;;; A hash going by the value

(defun rust-hash (x)
  "A hash code for the Rust value X, going by the value: the same for any
two that RUST-EQUAL calls equal. It is what a table goes by whose keys are of
a type that is all the library's, and what Lisp has, which knows no type. A
struct or an enum that has a `hash` of its own is asked for it (:hash, which
feeds a hasher); a struct of the runtime's may give a code itself (:hash-code)."
  (typecase x
    (string (sxhash x))
    (vector (let ((hash (sxhash (length x))))
              (loop for item across x
                    do (setf hash (sb-int:mix hash (rust-hash item))))
              hash))
    (loc (rust-hash (loc-value x)))
    (structure-object
     (let ((code (impl-of x :hash-code)))
       (if code
           (funcall code x)
           (let ((own (impl-of x :hash)))
             (if own
                 (hash-code own x)
                 (let ((hash (sxhash (type-of x))))
                   (dolist (name (struct-slot-names x) hash)
                     (setf hash (sb-int:mix hash (rust-hash (slot-value x name)))))))))))
    (t (sxhash x))))

(defun hash-into (x state)
  "X goes into the hasher STATE going by the value, as RUST-HASH goes: for
Lisp, and for a type of the library's that says nothing more of itself. A
struct or an enum that has a `hash` of its own is asked for it, and a trait
object, which holds its type, feeds what that type feeds (HASH-AS). Text and
a char feed what their types feed, and an integer what one of 64 bits feeds:
a value does not say how wide its type is. Anything else feeds its RUST-HASH."
  (typecase x
    (string (hasher-write-str state x))
    (character (hasher-feed state (char-code x) :u32))
    (integer (if (typep x '(or (signed-byte 64) (unsigned-byte 64)))
                 (hasher-feed state x :i64)
                 (hasher-feed state x :i128)))
    (loc (hash-into (loc-value x) state))
    (dyn-box (hash-as (dyn-value x) (dyn-box-type x) state))
    (pointer (hash-pointer x state))
    (t (let ((own (and (typep x 'structure-object) (impl-of x :hash))))
         (if own
             (funcall own x state)
             (hasher-feed state (rust-hash x) :u64)))))
  nil)

(defun hash-ordering (ordering state)
  "An Ordering, which is the library's: an i8 that is -1, 0 or 1."
  (hasher-feed state (ecase ordering (:less -1) (:equal 0) (:greater 1)) :i8)
  nil)

(defparameter *number-sizes*
  '(:u8 1 :i8 1 :u16 2 :i16 2 :u32 4 :i32 4 :u64 8 :i64 8 :usize 8 :isize 8 :u128 16 :i128 16)
  "How many bytes a number of each of Rust's integer types is.")

(defun number-size (type)
  "How many bytes a number of the Rust type TYPE is: NIL if it is no integer."
  (and (symbolp type) (getf *number-sizes* type)))

(defun hasher-feed-as (state value type)
  "HASHER-FEED, of a TYPE that is only known now."
  (macrolet ((each ()
               `(ecase type
                  ,@(loop for (type) on '(:u8 :i8 :u16 :i16 :u32 :i32 :u64 :i64 :usize :isize
                                          :u128 :i128)
                          collect `(,type (hasher-feed state value ,type))))))
    (each)))

(defun hash-as (x type state)
  "X goes into the hasher STATE as a value of the Rust type TYPE, which is a
type as compiled code holds one, a keyword or a list: what the `hash` of the
type feeds a hasher. This is the `hash` of a value whose type is not known
until it is hashed: of a trait object, an `impl Hash`, which holds its type.
\(Where the compiler knows the type it writes the same out, with no type to
read: see gen-hash.lisp, which has to feed what this does.)"
  (declare (notinline rc-cell-value))   ; (an Rc is defined after this: rt-rc.lisp)
  (flet ((held (part) (lambda (item state) (hash-as item part state))))
    (if (atom type)
        (case type
          ((:u8 :i8 :u16 :i16 :u32 :i32 :u64 :i64 :usize :isize :u128 :i128)
           (hasher-feed-as state x type))
          (:bool (hasher-feed state (if x 1 0) :u8))
          (:char (hasher-feed state (char-code x) :u32))
          ((:str :string) (hasher-write-str state x))
          (:unit nil)
          ((:os-str :os-string) (hasher-write-os-str state x))
          ((:c-str :c-string) (hash-as x '(:slice :u8) state))
          ((:duration :system-time) (hasher-write-duration state x))
          (t (hash-into x state)))
        (case (first type)
          (:ref (hash-as (if (loc-p x) (loc-value x) x) (third type) state))
          (:box (hash-as x (second type) state))
          ((:vec :slice :array)
           (hash-seq x state (held (second type)) (number-size (second type))))
          (:tuple (loop for part in (rest type)
                        for i from 0
                        do (hash-as (svref x i) part state)))
          (:option (hash-option x state (held (second type))))
          (:result (hash-result x state (held (second type)) (held (third type))))
          (:adt (let ((own (type-impl type :hash)))
                  (cond (own (funcall own x state))
                        ((eq (second type) 'ordering) (hash-ordering x state))
                        (t (hash-into x state)))))
          (:std (case (second type)
                  ((rc arc) (hash-as (rc-cell-value x) (third type) state))
                  ((vec-deque linked-list) (hash-seq x state (held (third type))))
                  (btree-map (hash-sorted-map x state (held (third type)) (held (fourth type))))
                  (btree-set (hash-sorted-map x state (held (third type))))
                  (t (hash-into x state))))
          (t (hash-into x state)))))
  nil)

;;; What the `hash` of a type of the library's feeds a hasher, where what it
;;; holds has a `hash` of its own: each is handed that, a function of a value
;;; and the hasher.

(defun hash-seq (row state each &optional size)
  "A Vec, an array, a slice, a VecDeque or a LinkedList: how many it holds,
and then each. SIZE: it holds numbers of as many bytes, side by side as Rust
has them, and those are written all at once."
  (declare (type function each))
  (hasher-feed state (length row) :usize)
  (hash-items row state each size))

(defun hash-items (row state each &optional size)
  "What `hash_slice` feeds: each item of ROW. See HASH-SEQ."
  (declare (type function each))
  (cond ((or (null size) (default-hasher-p state))
         (map nil (lambda (item) (funcall each item state)) row))
        ((= size 1)
         (hasher-write-bytes state (map 'vector (lambda (item) (logand item #xFF)) row)))
        (t (hasher-write-bytes
            state (apply #'concatenate 'vector
                         (map 'list (lambda (item) (int-to-bytes item size nil)) row)))))
  nil)

(defun hash-option (option state each)
  "An Option: which of the two it is, and what a Some holds."
  (declare (type function each))
  (cond ((some-p option)
         (hasher-feed state 1 :isize)
         (funcall each (some-value option) state))
        (t (hasher-feed state 0 :isize)))
  nil)

(defun hash-result (result state each-ok each-err)
  "A Result: which of the two it is, and what it holds."
  (declare (type function each-ok each-err))
  (cond ((ok-p result)
         (hasher-feed state 0 :isize)
         (funcall each-ok (ok-value result) state))
        (t (hasher-feed state 1 :isize)
           (funcall each-err (err-value result) state)))
  nil)

(defun hash-sorted-map (map state each-key &optional each-value)
  "A BTreeMap: how many entries it has, and then the key and the value of
each, in the map's order. A BTreeSet, which is handed no EACH-VALUE: each
element."
  (declare (type function each-key))
  (hasher-feed state (sorted-count map) :usize)
  (do-sorted (key value map)
    (funcall each-key key state)
    (when each-value (funcall (the function each-value) value state)))
  nil)

;;; Two paths are one when their components are, however they are written:
;;; `a//b` is `a/b`.
(defun fs-path-hash (path)
  (rust-hash (coerce (fs-path-components path) 'vector)))

(defun fs-path-hash-into (path state)
  "What the `hash` of a Path feeds the hasher STATE: the bytes of each
component but the root, and then a number that is made of how long each was,
so that `ab/c` is not `a/bc`."
  (let ((lengths 0))
    (declare (type hash-word lengths))
    (dolist (component (fs-path-components path))
      (unless (eq component :root)
        (let ((size (hasher-write-text state (case component
                                               (:cur ".")
                                               (:parent "..")
                                               (t component)))))
          (setf lengths (hash-word+ lengths size)
                lengths (hash-word-turned lengths 62)))))
    (hasher-feed state lengths :usize)))

(setf (getf (get 'fs-path 'rust-impls) :hash-code) 'fs-path-hash
      (getf (get 'fs-path 'rust-impls) :hash) 'fs-path-hash-into)

;;; ------------------------------------------------------------------
;;; Making a table

(defclass key-test (sb-mop:funcallable-standard-object)
  ((equal :initarg :equal :reader key-test-equal)
   (hash :initarg :hash :reader key-test-hash)
   (set :initarg :set :reader key-test-set-p)
   (builder :initarg :builder :accessor key-test-builder)
   (build :initarg :build :reader key-test-build))
  (:metaclass sb-mop:funcallable-standard-class)
  (:documentation "The test of a hash table that was made for keys of a type
with an `==` or a `hash` of its own, or by a program that hashes in its own
way: called with two keys, it says whether they are equal. It also has all
else that the table was made with, and says whether that is a HashSet: so that
a table like it can be made (MAKE-TABLE-LIKE), which HASH-TABLE-TEST is all
there is to go by for. See KEYED-TABLE."))

(defun keyed-table (equal hash set capacity &optional builder build)
  "A hash table for keys of a type that has EQUAL for its `==`, and HASH for
its `hash`: a function of a key and the hasher that it feeds. That is one of
the library's own; or with BUILD, what that gives of BUILDER, the table's
`BuildHasher` (docs/adr/0031)."
  (declare (type function equal hash))
  (let ((test (make-instance 'key-test :equal equal :hash hash :set set
                                       :builder builder :build build)))
    (sb-mop:set-funcallable-instance-function test equal)
    (make-hash-table :test test
                     :hash-function (if build
                                        (lambda (key)
                                          (declare (type function build))
                                          (hash-code-by hash key
                                                        (funcall build (key-test-builder test))))
                                        (lambda (key) (hash-code hash key)))
                     :size (max capacity 7))))

(defun make-hash-map (&optional (capacity 0) equal hash builder build)
  "HashMap::new, and with_capacity. With EQUAL and HASH, the `==` and the
`hash` of the type of its keys, it finds a key by those (KEYED-TABLE), and
hashes with what BUILD makes of BUILDER, if it is handed one; else by
RUST-EQUAL and RUST-HASH, which go by the value."
  (if equal
      (keyed-table equal hash nil capacity builder build)
      (make-hash-table :test 'rust-equal :hash-function 'rust-hash :size (max capacity 7))))

(defun table-builder (table)
  "The `BuildHasher` that the HashMap or HashSet TABLE was made with."
  (key-test-builder (hash-table-test table)))

(defun (setf table-builder) (builder table)
  (setf (key-test-builder (hash-table-test table)) builder))

(defun rust-set-equal (a b)
  "RUST-EQUAL, by the name that a HashSet has for its test."
  (rust-equal a b))

(defun make-hash-set (&optional (capacity 0) equal hash builder build)
  "HashSet::new, and with_capacity: see MAKE-HASH-MAP."
  (if equal
      (keyed-table equal hash t capacity builder build)
      (make-hash-table :test 'rust-set-equal :hash-function 'rust-hash :size (max capacity 7))))

;;; What a key lends by an `impl Borrow` of the program's own, and that a table
;;; is asked for a key with: `impl Borrow<str> for Name`, and `ages.get("ada")`.
;;; It is no key, so it goes to the table with all that there is to know of it;
;;; and the functions that a table with such keys is made with look for it.

(defstruct (lent-key (:constructor lent-key (value lend &key equal hash order)) (:copier nil))
  value
  (lend nil :type function)             ; what a key lends: the `borrow` of its type
  equal hash                            ; the `==` and the `hash` of what is lent
  order)                                ; or its order, for a table that keeps one

(defun lending-equal (equal)
  "EQUAL, the `==` of two keys, for keys that lend."
  (declare (type function equal))
  (flet ((lent-equal (lent key)
           (funcall (the function (lent-key-equal lent)) (lent-key-value lent)
                    (funcall (lent-key-lend lent) key))))
    (lambda (a b)
      (cond ((lent-key-p a) (lent-equal a b))
            ((lent-key-p b) (lent-equal b a))
            (t (funcall equal a b))))))

(defun lending-hash (hash)
  "HASH, the `hash` of a key, for keys that lend."
  (declare (type function hash))
  (lambda (key state)
    (if (lent-key-p key)
        (funcall (the function (lent-key-hash key)) (lent-key-value key) state)
        (funcall hash key state))))

(defun lending-order (order)
  "ORDER, the `cmp` of two keys, for keys that lend. (See ORDERING-BY.)"
  (flet ((lent (key lent) (funcall (lent-key-lend lent) key)))
    (lambda (a b)
      (cond ((lent-key-p a) (ordering-by (lent-key-order a) (lent-key-value a) (lent b a)))
            ((lent-key-p b) (ordering-by (lent-key-order b) (lent a b) (lent-key-value b)))
            (t (ordering-by order a b))))))

(defun hash-set-p (table)
  "Is the hash table TABLE a HashSet? An element of a set and the value it is
kept under are one thing, with one owner; a key of a map and its value are two,
though a program may have put the same `Rc` in as both."
  (let ((test (hash-table-test table)))
    (if (symbolp test)
        (eq test 'rust-set-equal)
        (and (typep test 'key-test) (key-test-set-p test)))))

(declaim (inline key-value))
(defun key-value (key)
  "What a map is asked about: the key itself, from behind a `&mut` if need be."
  (if (loc-p key) (loc-value key) key))

(defun option-of-entry (value found)
  (if found (some value) :none))

;;; ------------------------------------------------------------------
;;; A map or a set of either kind: a hash table, which is a HashMap or a
;;; HashSet; or a SORTED-MAP (rt-collections.lisp), which is a BTreeMap or a
;;; BTreeSet. All that follows asks its questions of a table through these, and
;;; so answers for both kinds.

(declaim (inline table-get (setf table-get) table-count))

(defun table-get (key table)
  "The value that TABLE has for KEY, and whether it has one."
  (if (hash-table-p table) (gethash key table) (sorted-get key table)))

(defun (setf table-get) (value key table)
  "A key that TABLE has already stays, and its value gives way."
  (if (hash-table-p table)
      (setf (gethash key table) value)
      (sorted-put key value table)))

(defun table-count (table)
  (if (hash-table-p table) (hash-table-count table) (sorted-count table)))

(defun table-remove (key table)
  "True if KEY was there."
  (if (hash-table-p table) (remhash key table) (sorted-remove key table)))

(defun table-clear (table)
  (if (hash-table-p table) (clrhash table) (sorted-clear table))
  nil)

(defun table-set-p (table)
  "Is TABLE a set? An element of a set and the value it is kept under are one
thing, with one owner."
  (if (hash-table-p table) (hash-set-p table) (sorted-set-p table)))

(defun table-keys (table)
  "The keys of TABLE as they are when this is called: in ascending order,
of a table that keeps them so."
  (if (hash-table-p table)
      (loop for key being the hash-keys of table collect key)
      (let ((keys '()))
        (do-sorted (key value table) (push key keys))
        (nreverse keys))))

(defun table-values (table)
  (if (hash-table-p table)
      (loop for value being the hash-values of table collect value)
      (let ((values '()))
        (do-sorted (key value table) (push value values))
        (nreverse values))))

(defun table-entries (table)
  "The entries of TABLE, each a (key, value) tuple."
  (if (hash-table-p table)
      (loop for key being the hash-keys of table using (hash-value value)
            collect (vector key value))
      (let ((entries '()))
        (do-sorted (key value table) (push (vector key value) entries))
        (nreverse entries))))

(defmacro do-table ((key value table) &body body)
  "Run BODY for each key of TABLE and its value. TABLE must not be changed
meanwhile, and BODY cannot leave early."
  (let ((tab (gensym "TABLE")) (each (gensym "EACH")))
    `(let ((,tab ,table))
       (flet ((,each (,key ,value)
                (declare (ignorable ,key ,value))
                ,@body))
         (declare (dynamic-extent #',each))
         (if (hash-table-p ,tab)
             (maphash #',each ,tab)
             (do-sorted (key value ,tab) (,each key value)))))))

(defun table-iter (table items)
  "An iterator over ITEMS, which were taken from TABLE: from either end, for
a table that keeps an order."
  (if (hash-table-p table) (list-iter items) (both-ends items)))

(defun make-table-like (table)
  "An empty table of TABLE's kind, with room for what TABLE holds."
  (cond ((not (hash-table-p table))
         (if (sorted-set-p table)
             (make-btree-set (sorted-map-compare table))
             (make-btree-map (sorted-map-compare table))))
        ;; (one that was made for its keys' type: by the same functions)
        ((typep (hash-table-test table) 'key-test)
         (let ((test (hash-table-test table)))
           (keyed-table (key-test-equal test) (key-test-hash test) (key-test-set-p test)
                        (hash-table-count table)
                        (key-test-builder test) (key-test-build test))))
        ((hash-set-p table) (make-hash-set (hash-table-count table)))
        (t (make-hash-map (hash-table-count table)))))

;;; ------------------------------------------------------------------
;;; HashMap<K, V> and BTreeMap<K, V>

(defun hash-map-insert (map key value)
  "insert => what KEY held before. A key that is there already stays."
  (multiple-value-bind (old found) (table-get key map)
    (setf (table-get key map) value)
    (option-of-entry old found)))

(defun hash-map-get (map key)
  (multiple-value-call #'option-of-entry (table-get (key-value key) map)))

(defun hash-map-get-mut (map key)
  "get_mut, where the value is not an object that can be changed in place: a
locative to where the map keeps it."
  (let ((key (key-value key)))
    (if (nth-value 1 (table-get key map))
        (some (locative (table-get key map)))
        :none)))

(defun hash-map-contains-key (map key)
  (nth-value 1 (table-get (key-value key) map)))

(defun hash-map-index (map key)
  "map[&key]"
  (multiple-value-bind (value found) (table-get (key-value key) map)
    (if found value (panic "no entry found for key"))))

(defun hash-map-remove (map key)
  (let ((key (key-value key)))
    (multiple-value-bind (value found) (table-get key map)
      (when found (table-remove key map))
      (option-of-entry value found))))

(defun plain-key-p (key)
  "Is KEY one that no program can tell from another that is equal to it?"
  (or (stringp key) (symbolp key) (numberp key) (characterp key)))

(defun some-key (map)
  "One of the keys of MAP, which has some."
  (if (hash-table-p map)
      (loop for key being the hash-keys of map return key)
      (svref (sorted-map-keys map) (sorted-map-start map))))

(defun stored-key (map key)
  "The key of MAP that is equal to KEY: the map's own, which a program can
tell from KEY when its `==` does not look at everything, or when it is shared:
a map of `Arc<str>`s is asked with a `&str`, and has an `Arc` to give."
  (cond ((zerop (table-count map)) key)
        ((and (plain-key-p key) (plain-key-p (some-key map))) key)
        ((hash-table-p map)
         (let ((test (hash-table-test map)))
           (loop for mine being the hash-keys of map
                 when (funcall test mine key) return mine)))
        (t (sorted-stored-key map key))))

(defun hash-map-get-key-value (map key)
  (let ((key (key-value key)))
    (multiple-value-bind (value found) (table-get key map)
      (if found (some (vector (stored-key map key) value)) :none))))

(defun hash-map-remove-entry (map key)
  (let ((entry (hash-map-get-key-value map key)))
    (when (some-p entry) (table-remove (key-value key) map))
    entry))

(defun hash-map-entries (map) (table-entries map))

(defun hash-map-iter (map)
  "The entries of MAP as (key, value) tuples, as they are when this is called."
  (table-iter map (table-entries map)))

(defun hash-map-iter-mut (map)
  "The entries of MAP, each value as a locative to where the map keeps it."
  (table-iter map (loop for key in (table-keys map)
                        collect (let ((key key))
                                  (vector key (locative (table-get key map)))))))

(defun hash-map-keys (map)
  (table-iter map (table-keys map)))

(defun hash-map-values (map)
  (table-iter map (table-values map)))

(defun hash-map-values-mut (map)
  (table-iter map (loop for key in (table-keys map)
                        collect (let ((key key)) (locative (table-get key map))))))

(defun hash-map-drain (map)
  (prog1 (hash-map-iter map) (table-clear map)))

(defun hash-map-clear (map) (table-clear map))

(defun hash-map-extend (map entries &optional how value-first)
  "extend. With HOW, which says how the map is dropped (see DROP-AS): the map
keeps the key it has, so the one that came is dropped, and then the value that
gives way to the one it came with. With VALUE-FIRST, the value goes first."
  (do-iter (entry entries)
    (let ((key (aref entry 0)))
      (when how
        (multiple-value-bind (old found) (table-get key map)
          (when found
            (when value-first (drop-as old (third how)))
            (drop-as key (second how))
            (unless value-first (drop-as old (third how))))))
      (setf (table-get key map) (aref entry 1))))
  nil)

(defun iter-collect-map (entries &optional how equal hash builder build)
  "What `collect` and `from` make a HashMap of: see HASH-MAP-EXTEND. EQUAL
and HASH are the `==` and the `hash` of the type of its keys, where that has
them of its own, and BUILDER is what it hashes with: see MAKE-HASH-MAP."
  (let ((map (make-hash-map 0 equal hash builder build)))
    (hash-map-extend map entries how)
    map))

(defun hash-map-retain (map keep by-locative &optional how)
  "retain: KEEP is asked about each key and the `&mut` to its value. With
HOW, which says how the map is dropped, what is not kept is dropped."
  (declare (type function keep))
  (dolist (entry (table-entries map))
    (let ((key (aref entry 0)))
      (unless (funcall keep key (if by-locative (locative (table-get key map)) (aref entry 1)))
        (when how
          (drop-as key (second how))
          (drop-as (table-get key map) (third how)))
        (table-remove key map))))
  nil)

(defun table-extract-if (table bounds passes &optional by-locative)
  "extract_if of a map or a set: what PASSES says yes to, taken out of TABLE
as it is asked for. BOUNDS, if any, are of the keys that are gone through."
  (declare (type function passes))
  (let ((keys (if bounds
                  (multiple-value-bind (from below) (sorted-bounds table bounds)
                    (loop for at from from below below collect (svref (sorted-map-keys table) at)))
                  (coerce (table-keys table) 'list)))
        (set (table-set-p table)))
    (make-iter
     (lambda ()
       (loop
         (when (null keys) (return '%done))
         (let ((key (pop keys)))
           (when (cond (set (funcall passes key))
                       (by-locative (funcall passes key (locative (table-get key table))))
                       (t (funcall passes key (values (table-get key table)))))
             (let ((value (table-get key table)))
               (table-remove key table)
               (return (if set key (vector key value)))))))))))

(defun table-capacity (table)
  "HashMap::capacity, and HashSet's: there is always room for more here."
  (max (hash-table-count table) (hash-table-size table)))

(defun table-get-disjoint (map keys by-locative)
  "HashMap::get_disjoint_mut: an Option of the `&mut` to what each of KEYS has."
  (let ((keys (map 'simple-vector #'key-value keys)))
    (loop for (key . others) on (coerce keys 'list)
          do (when (and (nth-value 1 (table-get key map))
                        (find-if (lambda (other) (rust-equal key other)) others))
               (panic "duplicate keys found")))
    (map 'simple-vector
         (lambda (key) (if by-locative (hash-map-get-mut map key) (hash-map-get map key)))
         keys)))

;;; map.entry(key): the place in the map where KEY is, or would be

(defstruct (map-entry (:constructor make-map-entry (map key)) (:copier nil))
  map key)

;;; An `Entry` is an enum of Rust's, and what its variants hold are types of
;;; their own there: here an `Entry::Occupied(e)` is a MAP-ENTRY that is found
;;; to have something in the map, and the `e` in it is that same MAP-ENTRY
;;; (`#[records = "entry"]`, in src/library/std/collections/hash_map.rs).

(defun entry-occupied-p (entry)
  (nth-value 1 (table-get (map-entry-key entry) (map-entry-map entry))))
(defun entry-vacant-p (entry) (not (entry-occupied-p entry)))

(deftype entry-record () 'map-entry)
(deftype entry-occupied () '(and map-entry (satisfies entry-occupied-p)))
(deftype entry-vacant () '(and map-entry (satisfies entry-vacant-p)))
(dolist (variant '(entry-occupied entry-vacant))
  (setf (get variant 'runtime-record) t))

(declaim (inline entry-value make-entry-occupied make-entry-vacant))
(defun entry-value (entry) entry)
(defun make-entry-occupied (entry) entry)
(defun make-entry-vacant (entry) entry)

(defun entry-key (entry)
  "Entry::key: the key that the map has, where it has one that is equal to the
one the entry was made with; and that one, where it has none."
  (let ((map (map-entry-map entry)) (key (map-entry-key entry)))
    (if (nth-value 1 (table-get key map))
        (stored-key map key)
        key)))

(defun entry-or-insert-with (entry make by-locative &optional key-how)
  "Entry::or_insert_with: put what MAKE returns under the key if nothing is
there. => the `&mut` to what is there now. Where something is there, the map
has a key of its own: the one the entry was given is dropped, as KEY-HOW says."
  (declare (type function make))
  (let ((map (map-entry-map entry)) (key (map-entry-key entry)))
    (multiple-value-bind (value found) (table-get key map)
      (cond ((not found)
             (setf value (funcall make)
                   (table-get key map) value))
            (key-how (drop-as key key-how)))
      (if by-locative (locative (table-get key map)) value))))

(defun entry-or-insert (entry value by-locative &optional how key-how)
  "Entry::or_insert. Where something is there already, VALUE is not wanted:
it is dropped, as HOW says."
  (let ((used nil))
    (prog1 (entry-or-insert-with entry (lambda () (setf used t) value) by-locative key-how)
      (when (and how (not used)) (drop-as value how)))))

(defun entry-and-modify (entry change by-locative)
  "Entry::and_modify: CHANGE is given the `&mut` to the value, if there is one."
  (declare (type function change))
  (let ((map (map-entry-map entry)) (key (map-entry-key entry)))
    (multiple-value-bind (value found) (table-get key map)
      (when found
        (funcall change (if by-locative (locative (table-get key map)) value)))))
  entry)

(defun entry-value-there (entry by-locative)
  "OccupiedEntry::get, get_mut and into_mut. BY-LOCATIVE: the `&mut` is a locative."
  (let ((map (map-entry-map entry)) (key (map-entry-key entry)))
    (if by-locative (locative (table-get key map)) (values (table-get key map)))))

(defun entry-fill (entry value by-locative)
  "VacantEntry::insert => the `&mut` to VALUE, which is in the map now."
  (setf (table-get (map-entry-key entry) (map-entry-map entry)) value)
  (if by-locative (entry-value-there entry t) value))

(defun entry-insert-entry (entry value how)
  "Entry::insert_entry: VALUE is there now, whatever was: which is dropped, as HOW says."
  (multiple-value-bind (old found) (table-get (map-entry-key entry) (map-entry-map entry))
    (setf (table-get (map-entry-key entry) (map-entry-map entry)) value)
    (when (and how found) (drop-as old how)))
  entry)

(defun entry-replace (entry value)
  "OccupiedEntry::insert => what was there."
  (shiftf (table-get (map-entry-key entry) (map-entry-map entry)) value))

(defun entry-remove-entry (entry)
  "OccupiedEntry::remove_entry => (key, value), which the map has no more."
  (let ((map (map-entry-map entry)) (key (map-entry-key entry)))
    (prog1 (vector (stored-key map key) (table-get key map))
      (table-remove key map))))

(defun entry-remove (entry)
  "OccupiedEntry::remove => the value, which the map has no more."
  (svref (entry-remove-entry entry) 1))

;;; {:?} of an entry says what it holds as well
(defun write-entry-held (entry types stream indent)
  "`OccupiedEntry { key: .., value: .. }`, or `VacantEntry(..)`. TYPES are those of a key and of
a value. (What a HashMap has says that there is more that it does not show.)"
  (let ((map (map-entry-map entry)) (key (debug-item (entry-key entry) (first types))))
    (if (entry-occupied-p entry)
        (write-items stream indent "OccupiedEntry" "}"
                     (list (cons "key" (cdr key))
                           (debug-item (values (table-get (map-entry-key entry) map)) (second types) "value"))
                     :braces t :more (hash-table-p map))
        (write-items stream indent "VacantEntry(" ")" (list key)))))

(defun write-entry-debug (entry type stream indent)
  (write-items stream indent "Entry(" ")"
               (list (cons nil (lambda (stream indent)
                                 (write-entry-held entry (cddr type) stream indent))))))

(dolist (kind '(occupied-entry vacant-entry ordered-occupied-entry ordered-vacant-entry))
  (setf (get kind 'debug-writer)
        (lambda (entry type stream indent)
          (write-entry-held entry (cddr type) stream indent))))

(defun sorted-end-occupied (map last)
  "BTreeMap::first_entry and last_entry."
  (let ((end (sorted-end-entry map last)))
    (if (eq end :none) :none (some (make-map-entry map (svref (some-value end) 0))))))

;;; ------------------------------------------------------------------
;;; HashSet<T> and BTreeSet<T>

(defun hash-set-insert (set item)
  "insert => was it new? One that is there already stays."
  (cond ((nth-value 1 (table-get item set)) nil)
        (t (setf (table-get item set) item) t)))

(defun hash-set-replace (set item)
  "replace: ITEM goes in, in place of its equal. => the one it replaced"
  (multiple-value-bind (old found) (table-get item set)
    (when found (table-remove item set))
    (setf (table-get item set) item)
    (option-of-entry old found)))

(defun hash-set-remove (set item)
  (table-remove (key-value item) set))

(defun hash-set-take (set item)
  (hash-map-remove set item))

(defun hash-set-extend (set items &optional how)
  (do-iter (item items)
    (unless (hash-set-insert set item)
      (drop-as item how)))              ; the set has one like it
  nil)

(defun iter-collect-set (items &optional how equal hash builder build)
  "What `collect` and `from` make a HashSet of. HOW: how an element is dropped.
EQUAL and HASH: see MAKE-HASH-MAP."
  (let ((set (make-hash-set 0 equal hash builder build)))
    (hash-set-extend set items how)
    set))

(defun hash-set-retain (set keep &optional how)
  (declare (type function keep))
  (dolist (item (table-keys set))
    (unless (funcall keep item)
      (table-remove item set)
      (drop-as item how)))
  nil)

(defun hash-set-drain (set)
  (prog1 (hash-map-keys set) (table-clear set)))

(defun lacking (items set)
  "Those of ITEMS that SET has none like."
  (loop for item in items
        unless (nth-value 1 (table-get item set)) collect item))

(defun both-of (set items more)
  "An iterator over ITEMS and MORE, which are of two sets like SET and have
nothing in common: the one and then the other, or all in their order where
SET keeps one."
  (list-iter (if (hash-table-p set)
                 (nconc items more)
                 (merge 'list items more (less-by (sorted-map-compare set))))))

(defun hash-set-union (a b)
  "The elements of A, and those of B that A lacks."
  (both-of a (table-keys a) (lacking (table-keys b) a)))

(defun hash-set-difference (a b)
  (list-iter (lacking (table-keys a) b)))

(defun hash-set-intersection (a b)
  (list-iter (loop for item in (table-keys a)
                   when (nth-value 1 (table-get item b)) collect item)))

(defun hash-set-symmetric-difference (a b)
  (both-of a (lacking (table-keys a) b) (lacking (table-keys b) a)))

(defun hash-set-subset-p (a b)
  (null (lacking (table-keys a) b)))

(defun hash-set-disjoint-p (a b)
  (loop for item in (table-keys a)
        never (nth-value 1 (table-get item b))))

(defun table-append (table other &optional how)
  "BTreeMap::append and BTreeSet::append: what OTHER has goes into TABLE, and
OTHER is left with nothing. Where both have a key, TABLE keeps its own, with
the value that OTHER had for it. HOW: how the map is dropped, or the element
of a set, for what gives way."
  (if (table-set-p table)
      (hash-set-extend table (list-iter (table-keys other)) how)
      ;; (the value that gives way goes before the key that came with the other)
      (hash-map-extend table (list-iter (table-entries other)) how t))
  (table-clear other))

;;; ------------------------------------------------------------------
;;; What the runtime does with any value, done with a hash table. (A
;;; SORTED-MAP sees to its own: see rt-collections.lisp.)

(defun clone-hash-table (table)
  (let ((copy (make-table-like table))
        (set (hash-set-p table)))
    (when (and (typep (hash-table-test table) 'key-test) (table-builder table))
      (setf (table-builder copy) (clone-value (table-builder table))))
    (maphash (lambda (key value)
               ;; (a set's element is its own value: one clone serves as both)
               (let ((key* (clone-value key)))
                 (setf (gethash key* copy) (if set key* (clone-value value)))))
             table)
    copy))

(defun hash-tables-equal (a b &optional (test #'rust-equal))
  "`==` on two maps: the same keys, with values that are equal by TEST. And
on two sets: the same elements, which is for the sets to say."
  (declare (type function test))
  (and (= (hash-table-count a) (hash-table-count b))
       (let ((set (hash-set-p a)))
         (loop for key being the hash-keys of a using (hash-value value)
               always (multiple-value-bind (other found) (gethash key b)
                        (and found (or set (funcall test value other))))))))

(defun assign-hash-table (target source)
  "`*map = other`: TARGET comes to hold what SOURCE holds."
  (unless (eq target source)
    (clrhash target)
    ;; (and hashes as SOURCE does, if they are of a type that says how)
    (when (and (typep (hash-table-test target) 'key-test)
               (typep (hash-table-test source) 'key-test))
      (setf (table-builder target) (table-builder source)))
    (maphash (lambda (key value) (setf (gethash key target) value)) source)))

;;; {:?}

(flet ((map-writer (map type stream indent)
         (destructuring-bind (key-type value-type &optional hasher) (cddr type)
           (declare (ignore hasher))
           (write-items stream indent "{" "}"
                        (loop for entry in (table-entries map)
                              collect (let ((key (aref entry 0)) (value (aref entry 1)))
                                        (cons nil (lambda (stream indent)
                                                    (write-debug key key-type stream indent)
                                                    (write-string ": " stream)
                                                    (write-debug value value-type stream indent))))))))
       (set-writer (set type stream indent)
         (write-items stream indent "{" "}"
                      (loop for item in (table-keys set)
                            collect (debug-item item (third type))))))
  (setf (get 'hash-map 'debug-writer) #'map-writer
        (get 'btree-map 'debug-writer) #'map-writer
        (get 'hash-set 'debug-writer) #'set-writer
        (get 'btree-set 'debug-writer) #'set-writer))
