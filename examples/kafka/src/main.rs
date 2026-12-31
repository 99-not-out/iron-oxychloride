//! A client of Kafka's for the command line:
//!
//!     wharf BROKER topics
//!     wharf BROKER send TOPIC [KEY=]VALUE...
//!     wharf BROKER read TOPIC GROUP

use kafka::client::KafkaClient;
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
        let (key, value) = message.split_once('=').unwrap_or(("", message));
        wharf::send(&mut producer, topic, key, value)?;
    }
    println!("sent {}", messages.len());
    Ok(())
}

fn read(broker: String, topic: &str, group: &str) -> Result<()> {
    let mut consumer = wharf::consumer(vec![broker], topic, group)?;
    let mut count = 0;
    loop {
        let came = wharf::each(&mut consumer, |partition, offset, key, value| {
            println!("{partition}/{offset}: {key} {value}");
        })?;
        if came == 0 {
            println!("read {count}");
            return Ok(());
        }
        count += came;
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
