//! A client of Kafka's for the command line:
//!
//!     wharf BROKER topics
//!     wharf BROKER send TOPIC [KEY=]VALUE...
//!     wharf BROKER read TOPIC GROUP

use kafka::client::KafkaClient;
use kafka::producer::Record;
use kafka::Result;
use std::{env, process};

fn topics(broker: String) -> Result<()> {
    let mut client = KafkaClient::new(vec![broker]);
    client.load_metadata_all()?;
    let mut known: Vec<_> = client
        .topics()
        .iter()
        .map(|t| (t.name().to_owned(), t.partitions().len()))
        .collect();
    known.sort();
    for (name, partitions) in known {
        println!("{name}: {partitions}");
    }
    Ok(())
}

fn send(broker: String, topic: &str, messages: &[String]) -> Result<()> {
    let mut producer = wharf::producer(vec![broker])?;
    for message in messages {
        // messages with one key go to one partition; an empty key is none
        let (key, value) = message.split_once('=').unwrap_or(("", message));
        producer.send(&Record::from_key_value(topic, key, value))?;
    }
    println!("sent {}", messages.len());
    Ok(())
}

fn read(broker: String, topic: &str, group: &str) -> Result<()> {
    let mut consumer = wharf::consumer(vec![broker], topic, group)?;
    let mut count = 0;
    loop {
        let sets = consumer.poll()?;
        if sets.is_empty() {
            println!("read {count}");
            return Ok(());
        }
        for set in sets.iter() {
            for message in set.messages() {
                let key = String::from_utf8_lossy(message.key);
                let value = String::from_utf8_lossy(message.value);
                println!("{}/{}: {key} {value}", set.partition(), message.offset);
                count += 1;
            }
            consumer.consume_messageset(&set)?;
        }
        // Kafka is told that the group has read them
        consumer.commit_consumed()?;
    }
}

fn main() {
    let args: Vec<String> = env::args().skip(1).collect();
    let words: Vec<&str> = args.iter().map(String::as_str).collect();
    let done = match words[..] {
        [broker, "topics"] => topics(broker.to_owned()),
        [broker, "send", topic, _, ..] => send(broker.to_owned(), topic, &args[3..]),
        [broker, "read", topic, group] => read(broker.to_owned(), topic, group),
        _ => {
            eprintln!("usage: wharf BROKER topics | send TOPIC [KEY=]VALUE... | read TOPIC GROUP");
            process::exit(2);
        }
    };
    if let Err(e) = done {
        eprintln!("wharf: {e}");
        process::exit(1);
    }
}
