;;;; tides.lisp -- a Lisp program that talks to Kafka, by way of a Rust library.
;;;;
;;;; kafka-rust is a Kafka client in Rust. clrust compiles it to Lisp, so here
;;;; it is a Lisp library: its functions are functions and its structs are
;;;; structs. docs/kafka.md has how to fetch it and how to start a broker.
;;;;
;;;;   sbcl --eval '(require :asdf)' --load clrust.asd --eval '(asdf:load-system :clrust)' \
;;;;        --load examples/kafka/tides.lisp --eval '(tides:main "localhost:9092")' --quit

(defpackage :tides
  (:use :cl)
  (:export #:main))

(in-package :tides)

;;; The library, and what it needs: the packages RUST.WHARF and RUST.KAFKA.
(eval-when (:compile-toplevel :load-toplevel :execute)
  (rust:load-crate (directory-namestring (or *compile-file-truename* *load-truename*))))

(defun value (result)
  "What is in the Result that a Rust function returned, or an error."
  (if (rust:ok-p result)
      (rust:ok-value result)
      (error "Kafka: ~A" (rust.wharf:why (rust:err-value result)))))

(defun report (broker topic levels)
  "Sends LEVELS, a list of (port metres), each under the name of its port."
  (let ((producer (value (rust.wharf:producer (vector broker)))))
    (loop for (port metres) in levels
          do (value (rust.wharf:send producer topic port (format nil "~,1F" metres))))))

(defun high-water (broker topic group)
  "The highest level of each port, of what GROUP has not read yet: an alist."
  (let ((consumer (value (rust.wharf:consumer (vector broker) topic group)))
        (highest (make-hash-table :test 'equal)))
    ;; a Lisp closure, where Rust wants an `impl FnMut(i32, i64, &str, &str)`
    (flet ((note (partition offset port level)
             (declare (ignore partition offset))
             (let ((metres (let ((*read-default-float-format* 'double-float))
                             (read-from-string level))))
               (setf (gethash port highest) (max metres (gethash port highest metres))))))
      (loop until (zerop (value (rust.wharf:each consumer #'note)))
            ;; kafka-rust's own method, with nothing of wharf's in between
            do (value (rust.kafka.consumer:consumer.commit-consumed consumer))))
    (sort (loop for port being the hash-keys of highest using (hash-value metres)
                collect (cons port metres))
          #'string< :key #'car)))

(defun main (broker &optional (topic "tides"))
  (report broker topic '(("dover" 6.7) ("leith" 5.2) ("dover" 6.9) ("ullapool" 5.0) ("leith" 5.6)))
  (loop for (port . metres) in (high-water broker topic "harbour-office")
        do (format t "~10A~,1F~%" port metres))
  (format t "new since then: ~:[nothing~;~:*~A~]~%" (high-water broker topic "harbour-office")))
