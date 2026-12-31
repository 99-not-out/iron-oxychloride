//! What a program needs of kafka-rust that hangs on types: `send` there takes
//! any key and any value, and here each is text or bytes. Lisp calls these,
//! and everything of kafka-rust that is not generic it calls by itself.

use kafka::consumer::{Consumer, FetchOffset, GroupOffsetStorage};
use kafka::producer::{Producer, Record, RequiredAcks};
use kafka::Result;
use std::time::Duration;

/// Something that sends to the brokers at `hosts`, each a `host:port`.
pub fn producer(hosts: Vec<String>) -> Result<Producer> {
    Producer::from_hosts(hosts)
        .with_ack_timeout(Duration::from_secs(1))
        .with_required_acks(RequiredAcks::One)
        .create()
}

/// Sends text. Messages with one key go to one partition; an empty key is none.
pub fn send(producer: &mut Producer, topic: &str, key: &str, value: &str) -> Result<()> {
    producer.send(&Record::from_key_value(topic, key, value))
}

/// Sends bytes.
pub fn send_bytes(producer: &mut Producer, topic: &str, key: &[u8], value: &[u8]) -> Result<()> {
    producer.send(&Record::from_key_value(topic, key, value))
}

/// Something that reads `topic` for `group`, from where the group has got to:
/// from the first message, if it is new.
pub fn consumer(hosts: Vec<String>, topic: &str, group: &str) -> Result<Consumer> {
    Consumer::from_hosts(hosts)
        .with_topic(topic.to_owned())
        .with_group(group.to_owned())
        .with_fallback_offset(FetchOffset::Earliest)
        .with_offset_storage(Some(GroupOffsetStorage::Kafka))
        .with_fetch_max_wait_time(Duration::from_millis(250))
        .create()
}

/// Calls `f` with the partition, the offset, the key and the value of each
/// message that has come, and says how many there were: none, if none came in
/// a quarter of a second. `commit_consumed` then tells Kafka that the group
/// has read them.
pub fn each(consumer: &mut Consumer, mut f: impl FnMut(i32, i64, &str, &str)) -> Result<usize> {
    let mut count = 0;
    for set in consumer.poll()?.iter() {
        for message in set.messages() {
            let key = String::from_utf8_lossy(message.key);
            let value = String::from_utf8_lossy(message.value);
            f(set.partition(), message.offset, &key, &value);
            count += 1;
        }
        consumer.consume_messageset(&set)?;
    }
    Ok(count)
}

/// What `error` says. Lisp sees an error that has nothing in it, as
/// `NoHostReachable`, as a keyword, and a keyword does not know its text.
pub fn why(error: &kafka::Error) -> String {
    error.to_string()
}
