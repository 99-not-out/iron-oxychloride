# A Kafka client, for Rust and for Lisp

[kafka-rust](https://github.com/kafka-rust/kafka-rust) is a client for Apache
Kafka, ten thousand lines of other people's Rust. clrust compiles it, and
then there are two things to do with it. A Rust program can use it, as it
would with cargo. And a Lisp program can: what clrust makes of a Rust library
is a Lisp library, so here is a Kafka client for Common Lisp that nobody had
to write.

This page fetches it, starts a broker, and does both. The programs are in
[`examples/kafka/`](../examples/kafka/).

- [Fetching it](#fetching-it)
- [A broker](#a-broker)
- [From Rust](#from-rust)
- [From Lisp](#from-lisp)
- [What had to be changed](#what-had-to-be-changed)
- [What it can do, and how fast](#what-it-can-do-and-how-fast)

## Fetching it

```sh
examples/kafka/get.sh
```

```
kafka-rust is in build/kafka-rust, ready for clrust
```

The script needs git, python3 and cargo. It clones kafka-rust 0.11.0 at the
commit that this page was written with, makes [a few
changes](#what-had-to-be-changed) to the copy, and has cargo fetch the two
crates that are used as they are, `byteorder` and `fnv`. cargo compiles
nothing here. None of kafka-rust is in clrust's repository. It is under the
MIT licence or Apache's, as you choose, and so is what you build of it.

## A broker

This was tried with Kafka 3.8, listening without TLS. Kafka 4 will not do: it
has dropped the old versions of the protocol, which this client speaks. With
Docker:

```sh
docker run -d --name clrust-kafka -p 9092:9092 apache/kafka:3.8.0
docker exec clrust-kafka /opt/kafka/bin/kafka-topics.sh \
    --bootstrap-server localhost:9092 --create --topic tides --partitions 3
```

It takes a few seconds to start. `docker rm -f clrust-kafka` is the end of it.

## From Rust

`examples/kafka` is a package like any other. Its `Cargo.toml` names
kafka-rust by its path, and puts stand-ins in the place of three crates:

```toml
[dependencies]
kafka = { path = "../../build/kafka-rust", default-features = false }

[patch.crates-io]
crc = { path = "stand-ins/crc" }
twox-hash = { path = "stand-ins/twox-hash" }
tracing = { path = "stand-ins/tracing" }
```

`src/lib.rs` is a small library, `wharf`, which makes a producer and a
consumer in one call each, the way this example wants them. `src/main.rs` is a
program for the command line. This is how it sends, and how it reads:

```rust
for message in messages {
    // messages with one key go to one partition; an empty key is none
    let (key, value) = message.split_once('=').unwrap_or(("", message));
    producer.send(&Record::from_key_value(topic, key, value))?;
}
```

```rust
for set in sets.iter() {
    for message in set.messages() {
        let key = String::from_utf8_lossy(message.key);
        let value = String::from_utf8_lossy(message.value);
        println!("{}/{}: {key} {value}", set.partition(), message.offset);
        count += 1;
    }
    consumer.consume_messageset(&set)?;
}
```

clrust compiles it, the library, kafka-rust and what that needs in two
seconds, and runs it:

```
$ bin/clrust examples/kafka localhost:9092 send tides dover=6.7 leith=5.2 dover=6.9 ullapool=5.0
sent 4
$ bin/clrust examples/kafka localhost:9092 read tides log
0/0: ullapool 5.0
1/0: dover 6.7
1/1: leith 5.2
1/2: dover 6.9
read 4
$ bin/clrust examples/kafka localhost:9092 read tides log
read 0
```

A line is the partition, the offset, the key and the value. `log` is the
consumer group, and Kafka remembers how far that has read.

`build` makes an executable of it, which starts at once and needs neither
clrust nor Rust:

```
$ bin/clrust build --release examples/kafka -o build/wharf
clrust: writing /home/you/clrust/build/wharf
$ build/wharf localhost:9092 topics
__consumer_offsets: 50
tides: 3
$ build/wharf localhost:9092 send tide leith=5.4
wharf: Kafka Error (UnknownTopicOrPartition)
```

The same package builds with cargo, and that program prints the same, but for
the order in which it takes the partitions.

## From Lisp

`examples/kafka/tides.lisp` is a Lisp program. It loads the library and calls
it:

```lisp
(rust:load-crate "examples/kafka/")    ; => #<PACKAGE "RUST.WHARF">
```

Each crate is a package, and each module of it another: `RUST.WHARF` is the
small library, `RUST.KAFKA`, `RUST.KAFKA.CONSUMER` and the rest are
kafka-rust. The program imports nine functions of theirs, and to send is to call
two of them:

```lisp
(defun report (broker topic levels)
  "Sends LEVELS, a list of (port metres), each under the name of its port."
  (let ((producer (rust:value (producer (vector broker)))))
    (loop for (port metres) in levels
          for record = (record.from-key-value topic port (format nil "~,1F" metres))
          do (rust:value (producer.send producer record)))))
```

`Producer::send` is generic: it takes a record of any key and any value that
can be made bytes. Lisp says nothing of types, and need not: a call is compiled
for what it is given, [the first time that it is given
that](lisp-interop.md#what-is-generic). `rust:value` is what is in the `Ok`, or
an error of Lisp's that says what kafka-rust's says.

To read is to go through what has come. A `MessageSets` is a struct of
kafka-rust's own that a Rust `for` loop goes through, and `rust:do-each` does
what that would:

```lisp
(loop for sets = (rust:value (consumer.poll consumer))
      until (message-sets.is-empty sets)
      do (rust:do-each (set sets)
           (rust:do-each (message (message-set.messages set))
             (let ((port (text (rust.kafka.consumer:message-key message)))
                   (metres (metres (text (rust.kafka.consumer:message-value message)))))
               (setf (gethash port highest) (max metres (gethash port highest metres)))))
           (rust:value (consumer.consume-messageset consumer set)))
         (rust:value (consumer.commit-consumed consumer)))
```

The whole program sends five levels and prints the highest of each port:

```sh
sbcl --noinform --eval '(require :asdf)' --load clrust.asd --eval '(asdf:load-system :clrust)' \
     --load examples/kafka/tides.lisp --eval '(tides:main "localhost:9092")' --quit
```

```
dover     6.9
leith     5.6
ullapool  5.0
new since then: nothing
```

### At the prompt

A client that is compiled into the Lisp that you are typing at can be tried
one call at a time:

```lisp
(defvar *producer* (rust:value (rust.wharf:producer (vector "localhost:9092"))))

(defun send (topic key value)
  (rust.kafka.producer:producer.send
   *producer* (rust.kafka.producer:record.from-key-value topic key value)))

(send "tides" "oban" "4.0")                ; => #S(RUST:OK :VALUE NIL)
(send "tide" "oban" "4.0")
;; => #S(RUST:ERR :VALUE #<Kafka(UnknownTopicOrPartition)>)
(rust:value (send "tide" "oban" "4.0"))    ; an error: Kafka Error (UnknownTopicOrPartition)

(documentation 'rust.kafka.producer:producer.send 'function)
;; => "fn Producer::send<K, V>(&mut self, rec: &Record<K, V>) -> Result<(), Error>"

(defvar *consumer*
  (rust:value (rust.wharf:consumer (vector "localhost:9092") "tides" "desk")))
(defvar *sets* (rust:value (rust.kafka.consumer:consumer.poll *consumer*)))
(rust:do-each (set *sets*)
  (print (list (rust.kafka.consumer:message-set.partition set)
               (length (rust.kafka.consumer:message-set.messages set)))))
;; (0 3)
;; (1 7)

(rust.kafka.consumer:consumer.group *consumer*)    ; => "desk"
```

Rust's rules hold at each call. A key can be text or bytes, and not a number,
since kafka-rust does not say how a number is written. `(send "tides" 7 "4.0")`
is an error:

```
error[E0277]: the trait bound `i32: AsBytes` is not satisfied
  --> 1:1
   |
 1 | Producer::send(self, rec)
   | ^ the trait `AsBytes` is not implemented for `i32`
```

### When there is a library in between

`wharf` is there to save typing, and because a producer is made by a chain of
methods, which reads better in Rust. Nothing in kafka-rust needs it. A library
of your own over another crate is made the same way: a `Cargo.toml`, a few
functions, and `rust:load-crate`. It is worth having where a loop has to be
fast, since what it calls is settled when it is compiled.
[Lisp and Rust together](lisp-interop.md) has how each type looks from Lisp.

## What had to be changed

There are crates that clrust does not compile yet, and when this was made it
ran [no build script](reference/crates.md#build-scripts), which `thiserror` and
what it stands on have as well. It runs them now, but all that is told here was
tried with these changes, which `prepare.py` makes:

| | |
| --- | --- |
| `build.rs` | goes. It asks for the version of OpenSSL, which is not used |
| `thiserror` | `#[derive(Error)]` is on one enum. The script reads its attributes and writes out the impls that they stand for |
| `crc`, `twox-hash`, `tracing` | small crates of our own, in `examples/kafka/stand-ins/`, with what kafka-rust uses of them: CRC-32, XXH32, and macros that say nothing. The first two have tests against published values, since a broker checks the one, and the other says which partition a key goes to |
| a mistake | mended. `MessageSets::iter` took a partition with nothing in it for the end of the topic, and what was in the partitions after that was lost, under rustc as well. An `if let` is a `while let` now |

`git -C build/kafka-rust diff` shows all of it.

## What it can do, and how fast

It talks in plain text only. TLS is left out, and so is compression, with
`default-features = false`: a topic whose messages were compressed by
somebody else is an error to read. Metadata, single messages and batches,
groups that keep their offsets in Kafka, a broker that is not there and a
connection that was closed for being idle were all tried, and did what they do
under rustc. A group is kafka-rust's kind: its members do not share out the
partitions among them, and each reads all of what it was told to.

A hundred thousand messages of 100 bytes, sent to one partition in batches of
a thousand and read again, on one machine and with `--release`:

| | clrust | rustc |
| --- | ---: | ---: |
| to send them | 0.6 s | 0.15 s |
| to read them | 0.36 s | 0.06 s |

This is not part of the test suite, which fetches nothing and starts no
broker. `std::net`, which all of it stands on, is:
[the network](reference/network.md).
