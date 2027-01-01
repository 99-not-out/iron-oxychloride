# Confluent's Kafka client

[confluentinc/kafka-clients](https://github.com/confluentinc/kafka-clients) is
Confluent's own client for Apache Kafka, made from the Java one: a producer, a
consumer and an admin client, 108,000 lines of `async` Rust, and 162,000 more
that its build script writes from the descriptions of Kafka's messages. It is by
far the largest program that clrust has compiled. This page fetches it, starts a
broker, and sends something there and back.

[kafka-rust](kafka.md) is the smaller of the two clients that were tried, takes
two seconds to compile, and that page has how a Lisp program uses one. This one
is the newer, and speaks to newer brokers.

- [Fetching it](#fetching-it)
- [A broker](#a-broker)
- [There and back](#there-and-back)
- [What is put in the place of what](#what-is-put-in-the-place-of-what)
- [What was tried, and how fast it is](#what-was-tried-and-how-fast-it-is)

## Fetching it

```sh
examples/confluent/get.sh
```

```
the client is in build/confluent-kafka, ready for clrust
```

The script needs git, python3 and cargo. It clones the client at version 1.1.0,
has cargo build it once, which takes a minute or so, and copies its sources and
what its build script wrote to `build/confluent-kafka`. Then cargo fetches the
crates that are used as they are. None of the client is in clrust's repository.
It is under Apache's licence, version 2.0, and so is what you build of it.

## A broker

It has to be Kafka 4.0 or later: a consumer of this client's takes part in a group
only as those brokers have it (`group.protocol=consumer`). With Docker:

```sh
docker run -d --name clrust-kafka -p 9092:9092 apache/kafka:4.1.1
```

It takes a few seconds to start. `docker rm -f clrust-kafka` is the end of it.

## There and back

`examples/confluent` is a package with one program, `ferry`. It makes a topic of
three partitions, writes to it, reads in a group what it wrote, says how far it
has read, and takes the topic away. This is how it sends:

```rust
let producer: KafkaProducer<String, String> =
    KafkaProducer::new(config, StringSerializer::new(), StringSerializer::new())?;
let mut sent = Vec::new();
for i in 0..count {
    let record = ProducerRecord::with_key(
        topic.to_string(),
        Some(format!("berth-{}", i % 7)),
        Some(format!("tide {i}")),
    );
    sent.push(producer.send(record).await?);
}
```

and this is how it reads:

```rust
while seen < count && idle < 20 {
    let records = consumer.poll(Duration::from_secs(1)).await?;
    idle = if records.is_empty() { idle + 1 } else { 0 };
    for record in records {
        seen += 1;
        let key = record.key().cloned().unwrap_or_default();
        by_key
            .entry(key)
            .or_default()
            .extend(record.value().cloned());
    }
}
consumer.commit_sync().await?;
```

clrust takes four minutes to compile all of it, so it is worth making an
executable:

```
$ bin/clrust build --release examples/confluent -o build/ferry
clrust: writing /home/you/clrust/build/ferry
$ build/ferry localhost:9092 tides 50
made tides
written, and the last of each partition: {0: 20, 1: 6, 2: 21}
read 50
  berth-0: 8 from Some("tide 0") to Some("tide 49")
  berth-1: 7 from Some("tide 1") to Some("tide 43")
  berth-2: 7 from Some("tide 2") to Some("tide 44")
  berth-3: 7 from Some("tide 3") to Some("tide 45")
  berth-4: 7 from Some("tide 4") to Some("tide 46")
  berth-5: 7 from Some("tide 5") to Some("tide 47")
  berth-6: 7 from Some("tide 6") to Some("tide 48")
taken away
```

The same package builds with cargo, and that program prints the same. So it does
where something is wrong, with a topic that is there already, and with a broker
that is not, for which it looks for a minute:

```
$ build/ferry localhost:9092 tides-there 50
ferry: TopicExistsError: Topic 'tides-there' already exists.
$ build/ferry localhost:9999 tides 50
ferry: TimeoutError: Timed out waiting for a node assignment. Call: createTopics
```

`bin/clrust examples/confluent localhost:9092 tides 50` runs it as well. The
first time it compiles the client and what that needs, which takes four minutes.
Both are [kept](reference/crates.md#what-is-kept-between-runs), in 860 MB under
`target/`. After that it is running in some four seconds, which go into what the
client has that is generic and is compiled for the types of this program, and a
`build` takes seven. A package of your own with a library, and the same `Cargo.toml` but for
its name, can be [loaded into a Lisp](kafka.md#from-lisp), which then has it for
the session. The executable is of 164 MB: the client and its crates are a
hundred thousand functions of Lisp's.

## What is put in the place of what

`prepare.py` leaves the client's sources as they are but for one file, and
`Cargo.toml` names our own crates for some of those that it needs. They are small,
in plain Rust, and written for this, in `examples/confluent/stand-ins/`. Each has
what the client uses of the crate that it is named after, and no more. cargo
compiles them as well.

| | |
| --- | --- |
| `tokio`, `tokio-util`, `futures-util` | tasks, timers, channels, locks and TCP over `std` and its threads. tokio asks the system which of many sockets is ready, and std has no way to ask. Here one that is read has a thread that waits for it: right for some connections, and not for thousands |
| `bytes` | rows of bytes that share what they are part of |
| `indexmap`, `dashmap`, `memchr` | maps and searches without the unsafe code that makes those crates fast |
| `itertools` | the one that `ambassador` asks for, as small as what it asks |
| `crc32c`, `crc32fast` | checksums by a table |
| `rand`, `uuid` | numbers made from a seed out of `/dev/urandom`. They are not for keeping secrets. clrust's own `RandomState` gives [the same numbers in every run](reference/hashmap.md), and two clients must not make the same ones |
| `dns-lookup` | says that no address has a name that is known, which only matters to some ways to sign in |

`regex`, `log`, `rustc-hash`, `async-trait` and `ambassador` are the real ones, as
cargo fetched them, and the last two are [procedural
macros](reference/procedural-macros.md) over `syn`.

The file is `inline_future.rs`, which keeps a small future in a row of bytes
where there is room. Under clrust a future has no size in bytes, so each is in a
`Box`.

Compression and TLS are left out, and so is signing in.

## What was tried, and how fast it is

What `ferry` does, and a broker that is not there, or has the topic already: each
gave what it gives under rustc. So did 50,000 records, here with `--release`,
there and back, without the second in which the program waits for the new topic:

| | rustc | clrust |
| --- | --- | --- |
| 50,000 records there and back | 0.5 s | 2.7 s |

The client's own tests were not run.

That second is there for a reason. Under rustc too, with the real tokio and the
client as it was published, a producer that is given 50,000 records in the first
moments of a new topic may not get the first of them to the broker, and says so
after two minutes (`Expiring 702 record(s)`): ten times out of twelve here, and
not once in twelve with the pause.

This is not part of the test suite, which fetches nothing and starts no broker.
`async`, which all of it stands on, [is](reference/async.md).
