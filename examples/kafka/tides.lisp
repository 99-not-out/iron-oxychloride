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

;;; The library, and what it needs: the packages RUST.WHARF and RUST.KAFKA, and
;;; one for each module of kafka-rust's.
(eval-when (:compile-toplevel :load-toplevel :execute)
  (rust:load-crate (directory-namestring (or *compile-file-truename* *load-truename*))))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (import '(rust.wharf:producer rust.wharf:consumer
            rust.kafka.producer:record.from-key-value rust.kafka.producer:producer.send
            rust.kafka.consumer:consumer.poll rust.kafka.consumer:consumer.consume-messageset
            rust.kafka.consumer:consumer.commit-consumed
            rust.kafka.consumer:message-sets.is-empty rust.kafka.consumer:message-set.messages)))

(defun text (octets)
  (sb-ext:octets-to-string (coerce octets '(vector (unsigned-byte 8))) :external-format :utf-8))

(defun metres (text)
  (let ((*read-default-float-format* 'double-float))
    (read-from-string text)))

(defun report (broker topic levels)
  "Sends LEVELS, a list of (port metres), each under the name of its port."
  (let ((producer (rust:value (producer (vector broker)))))
    (loop for (port metres) in levels
          for record = (record.from-key-value topic port (format nil "~,1F" metres))
          do (rust:value (producer.send producer record)))))

(defun high-water (broker topic group)
  "The highest level of each port, of what GROUP has not read yet: an alist."
  (let ((consumer (rust:value (consumer (vector broker) topic group)))
        (highest (make-hash-table :test 'equal)))
    (loop for sets = (rust:value (consumer.poll consumer))
          until (message-sets.is-empty sets)
          do (rust:do-each (set sets)
               (rust:do-each (message (message-set.messages set))
                 (let ((port (text (rust.kafka.consumer:message-key message)))
                       (metres (metres (text (rust.kafka.consumer:message-value message)))))
                   (setf (gethash port highest) (max metres (gethash port highest metres)))))
               (rust:value (consumer.consume-messageset consumer set)))
             (rust:value (consumer.commit-consumed consumer)))
    (sort (loop for port being the hash-keys of highest using (hash-value metres)
                collect (cons port metres))
          #'string< :key #'car)))

(defun main (broker &optional (topic "tides"))
  (report broker topic '(("dover" 6.7) ("leith" 5.2) ("dover" 6.9) ("ullapool" 5.0) ("leith" 5.6)))
  (loop for (port . metres) in (high-water broker topic "harbour-office")
        do (format t "~10A~,1F~%" port metres))
  (format t "new since then: ~:[nothing~;~:*~A~]~%" (high-water broker topic "harbour-office")))
