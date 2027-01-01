//! How this example wants its producers and its consumers, each made in one
//! call. What they do after that is kafka-rust's own, for Rust and for Lisp.

use kafka::consumer::{Consumer, FetchOffset, GroupOffsetStorage};
use kafka::producer::{Producer, RequiredAcks};
use kafka::Result;
use std::time::Duration;

/// Something that sends to the brokers at `hosts`, each a `host:port`.
pub fn producer(hosts: Vec<String>) -> Result<Producer> {
    Producer::from_hosts(hosts)
        .with_ack_timeout(Duration::from_secs(1))
        .with_required_acks(RequiredAcks::One)
        .create()
}

/// Something that reads `topic` for `group`, from where the group has got to:
/// from the first message, if it is new. A `poll` waits for a quarter of a
/// second if nothing has come.
pub fn consumer(hosts: Vec<String>, topic: &str, group: &str) -> Result<Consumer> {
    Consumer::from_hosts(hosts)
        .with_topic(topic.to_owned())
        .with_group(group.to_owned())
        .with_fallback_offset(FetchOffset::Earliest)
        .with_offset_storage(Some(GroupOffsetStorage::Kafka))
        .with_fetch_max_wait_time(Duration::from_millis(250))
        .create()
}
