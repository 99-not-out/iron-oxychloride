// A round trip through a broker: a topic is made, records are written to it
// and read again, and the topic is taken away.
//
//     ferry BROKER TOPIC COUNT

use std::collections::{BTreeMap, HashMap};
use std::time::Duration;

use confluent_kafka::admin::{AdminClient, AdminClientConfig, NewTopic};
use confluent_kafka::common::Error;
use confluent_kafka::common::serialization::{StringDeserializer, StringSerializer};
use confluent_kafka::consumer::{Consumer, ConsumerConfig, KafkaConsumer};
use confluent_kafka::producer::{KafkaProducer, Producer, ProducerConfig, ProducerRecord};

fn settings(pairs: &[(&str, &str)]) -> HashMap<String, String> {
    pairs
        .iter()
        .map(|(name, value)| (name.to_string(), value.to_string()))
        .collect()
}

async fn write(broker: &str, topic: &str, count: usize) -> Result<(), Error> {
    let config = ProducerConfig::new(&settings(&[
        (ProducerConfig::BOOTSTRAP_SERVERS_CONFIG, broker),
        (ProducerConfig::CLIENT_ID_CONFIG, "ferry-writer"),
    ]))?;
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
    let mut last = BTreeMap::new();
    for future in sent {
        let at = future.get().await?;
        last.insert(at.partition(), at.offset());
    }
    println!("written, and the last of each partition: {last:?}");
    producer.close().await
}

async fn read(broker: &str, topic: &str, count: usize) -> Result<(), Error> {
    let config = ConsumerConfig::new(&settings(&[
        (ConsumerConfig::BOOTSTRAP_SERVERS_CONFIG, broker),
        (ConsumerConfig::GROUP_ID_CONFIG, &format!("{topic}-readers")),
        (ConsumerConfig::GROUP_PROTOCOL_CONFIG, "consumer"),
        (ConsumerConfig::AUTO_OFFSET_RESET_CONFIG, "earliest"),
        (ConsumerConfig::CLIENT_ID_CONFIG, "ferry-reader"),
    ]))?;
    let mut consumer =
        KafkaConsumer::new(config, StringDeserializer::new(), StringDeserializer::new())?;
    consumer
        .subscribe_with_topics(vec![topic.to_string()])
        .await?;
    let mut by_key: BTreeMap<String, Vec<String>> = BTreeMap::new();
    let (mut seen, mut idle) = (0, 0);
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
    println!("read {seen}");
    for (key, values) in &by_key {
        println!(
            "  {key}: {} from {:?} to {:?}",
            values.len(),
            values.first(),
            values.last()
        );
    }
    consumer.close().await
}

async fn trip(broker: &str, topic: &str, count: usize) -> Result<(), Error> {
    let config = AdminClientConfig::new(&settings(&[(
        AdminClientConfig::BOOTSTRAP_SERVERS_CONFIG,
        broker,
    )]))?;
    let admin = AdminClient::create(config)?;
    let made = admin.create_topics(&[NewTopic::with_num_partitions_replication_factor(
        topic,
        Some(3),
        Some(1),
    )]);
    made.all().get().await?;
    println!("made {topic}");
    // (a producer that is given a great deal for a topic that is this new may
    // not get all of it there, under rustc as well: see docs/confluent.md)
    tokio::time::sleep(Duration::from_secs(1)).await;
    write(broker, topic, count).await?;
    read(broker, topic, count).await?;
    admin
        .delete_topics_with_string_slice(&[topic.to_string()])
        .all()
        .get()
        .await?;
    println!("taken away");
    admin.close().await;
    Ok(())
}

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let [broker, topic, count] = args.as_slice() else {
        eprintln!("ferry BROKER TOPIC COUNT");
        std::process::exit(2);
    };
    let count = count.parse().expect("COUNT is a number");
    let runtime = tokio::runtime::Builder::new_multi_thread()
        .enable_all()
        .build()
        .expect("a runtime");
    if let Err(e) = runtime.block_on(trip(broker, topic, count)) {
        eprintln!("ferry: {e}");
        std::process::exit(1);
    }
}
