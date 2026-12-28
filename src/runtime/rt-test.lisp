;;;; rt-test.lisp -- the functions that #[test] marks, and running them
;;;;
;;;; A #[test] function is an ordinary function, which is compiled only where
;;;; `test` is set in *CFG*. Compiling one also notes it here, under its Rust
;;;; name, among the tests of its crate. RUN-TESTS calls each of those and says
;;;; what came of it in the words of Rust's own test harness: that is what
;;;; `clrust test` prints, and what `cargo test` would.

(in-package :clrust.runtime)

(defvar *crate-package* (find-package :rust-user)
  "The package that Rust definitions are compiled into unless another is
named: the crate of the prompt. RUN-TESTS runs its tests unless told of
another.")

(defstruct (rust-test (:copier nil))
  name                                  ; "tests::slack_water_is_the_first_hour"
  function                              ; the symbol of the Lisp function
  should-panic                          ; #[should_panic]: T, or the text it is to panic with
  ignore                                ; #[ignore]: T, or the reason it gives
  ret                                   ; the type it returns, where that is a Result
  at)                                   ; where it is: "tides.rs:64:8"

(sb-ext:define-load-time-global **tests** (make-hash-table :test 'equal :synchronized t)
  "The name of a crate's package => its tests: a table, Rust name => RUST-TEST.")

(defun crate-tests (package)
  "The tests of the crate in PACKAGE, by name."
  (let ((name (package-name (find-package package))))
    (or (gethash name **tests**)
        (setf (gethash name **tests**) (make-hash-table :test 'equal :synchronized t)))))

(defun register-test (package name function &key should-panic ignore ret at)
  "Note that FUNCTION is the test NAME of the crate in PACKAGE: what the
definition of a #[test] function does, besides defining the function."
  (setf (gethash name (crate-tests package))
        (make-rust-test :name name :function function :should-panic should-panic
                        :ignore ignore :ret ret :at at))
  name)

(defun call-test (test)
  "Call TEST, as the thread that Rust would start for it. => :RETURNED and
what it returned, or :PANICKED and what it panicked with."
  (let ((*this-thread* **main-thread**)
        (*panicking* nil)
        (*thread-locals* (list nil)))
    (handler-case
        (values :returned
                (unwind-protect (funcall (rust-test-function test))
                  (drop-thread-locals)))
      (rust-panic (p) (values :panicked (panic-message p)))
      ;; (whatever else Lisp signals in a test is the end of it, too)
      (error (e) (values :panicked (princ-to-string e))))))

(defun test-value-ok-p (value type out)
  "Is VALUE, which a test returned and which is of TYPE, a success? An `Err`
is not, and is shown on OUT; an `Ok` is what is in it."
  (cond ((not (and (consp type) (eq (car type) :result))) t)
        ((err-p value)
         (format out "Error: ~A~%" (debug-string (err-value value) (third type)))
         nil)
        (t (test-value-ok-p (ok-value value) (second type) out))))

(defun run-test (test)
  "Run TEST. => true if it passed; and what it printed, with what is to be
said of it if it did not."
  (let ((out (make-string-output-stream))
        (name (rust-test-name test))
        (expected (rust-test-should-panic test)))
    (multiple-value-bind (outcome value)
        (let ((*standard-output* out) (*error-output* out))
          (call-test test))
      (let ((passed
              (ecase outcome
                (:panicked
                 (format out "~&~%thread '~A' panicked:~%~A~%" name value)
                 (cond ((null expected) nil)
                       ((or (eq expected t) (search expected (princ-to-string value))) t)
                       (t (format out "note: panic did not contain expected string~%      ~
                                       panic message: ~A~% expected substring: ~A"
                                  (debug-string (princ-to-string value) :string)
                                  (debug-string expected :string))
                          nil)))
                (:returned
                 (cond (expected
                        (format out "note: test did not panic as expected~@[ at ~A~]"
                                (rust-test-at test))
                        nil)
                       (t (test-value-ok-p value (rust-test-ret test) out)))))))
        (values passed (get-output-stream-string out))))))

(defun run-tests (&key (package *crate-package*) (names nil names-p) filters exact
                       ignored include-ignored (stream *standard-output*))
  "Run the tests of the crate in PACKAGE: the functions marked #[test] that
were compiled with `test` set in *CFG*, in the order of their names, each with
what it prints kept back unless it fails. What is said of them on STREAM is
what Rust's test harness says.

NAMES, if given, are the only tests to look at. FILTERS are pieces of names:
a test is run if its name has one of them in it, or is one of them, with
EXACT. A test marked #[ignore] is not run, unless INCLUDE-IGNORED is true; with
IGNORED, those are the only ones that are.

Returns true if no test failed, then how many passed, failed, were ignored
and were left out."
  (let* ((all (sort (loop for test being the hash-values of (crate-tests package)
                          when (or (not names-p)
                                   (member (rust-test-name test) names :test #'string=))
                            collect test)
                    #'string< :key #'rust-test-name))
         (chosen (remove-if-not
                  (lambda (test)
                    (and (or (null filters)
                             (cl:some (lambda (filter)
                                        (if exact
                                            (string= filter (rust-test-name test))
                                            (search filter (rust-test-name test))))
                                      filters))
                         (or (not ignored) (rust-test-ignore test))))
                  all))
         (passed 0) (left-alone 0) (failures '())
         (start (get-internal-real-time)))
    (format stream "~%running ~D test~:P~%" (length chosen))
    (dolist (test chosen)
      (let ((name (rust-test-name test))
            (ignore (rust-test-ignore test)))
        (cond ((and ignore (not ignored) (not include-ignored))
               (incf left-alone)
               (format stream "test ~A ... ignored~@[, ~A~]~%" name (and (stringp ignore) ignore)))
              (t
               (multiple-value-bind (ok output) (run-test test)
                 (if ok
                     (incf passed)
                     (push (cons name output) failures))
                 (format stream "test ~A~:[~; - should panic~] ... ~:[FAILED~;ok~]~%"
                         name (rust-test-should-panic test) ok))))
        (finish-output stream)))
    (setf failures (nreverse failures))
    (when failures
      (format stream "~%failures:~%~%")
      (loop for (name . output) in failures
            do (format stream "---- ~A stdout ----~%~A~%" name output))
      (format stream "~%failures:~%~{    ~A~%~}" (mapcar #'car failures)))
    (format stream "~%test result: ~:[FAILED~;ok~]. ~D passed; ~D failed; ~D ignored; ~
                    0 measured; ~D filtered out; finished in ~,2Fs~%~%"
            (null failures) passed (length failures) left-alone
            (- (length all) (length chosen))
            (/ (- (get-internal-real-time) start) internal-time-units-per-second))
    (finish-output stream)
    (values (null failures) passed (length failures) left-alone
            (- (length all) (length chosen)))))
