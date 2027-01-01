// A future holds what its function was given, and what its block took, until it
// is done with.

use std::future::Future;

struct Log {
    lines: Vec<String>,
}

impl Log {
    async fn add(&mut self, line: &str) -> usize {
        self.lines.push(line.to_string());
        self.lines.len()
    }
}

async fn length(text: &String) -> usize {
    text.len()
}

async fn keep(text: String) -> String {
    text
}

async fn two_at_once(mut log: Log) -> usize {
    let first = log.add("one");
    let second = log.add("two");
    first.await + second.await
}

async fn moved_while_lent(text: String) -> usize {
    let asked = length(&text);
    drop(text);
    asked.await
}

async fn moved_twice(text: String) {
    for _ in 0..2 {
        keep(text).await;
    }
}

async fn taken_by_a_block(text: String) -> usize {
    let block = async move { text.len() };
    text.len() + block.await
}

async fn changed_while_lent() -> u32 {
    let mut n = 1;
    let asked = async { n + 1 };
    n = 5;
    asked.await + n
}

async fn pushed_while_lent() -> usize {
    let mut all = vec![1];
    let more = async {
        all.push(2);
    };
    let count = all.len();
    more.await;
    count
}

fn outlives_a_local() -> impl Future<Output = usize> {
    let text = String::from("gone");
    async { text.len() }
}

fn outlives_a_parameter(n: u32) -> impl Future<Output = u32> {
    async { n + 1 }
}

// (what is over by then is no loan)
async fn one_after_the_other(mut log: Log) -> usize {
    let first = log.add("one").await;
    let second = log.add("two").await;
    log.lines.push(String::new());
    first + second
}

fn main() {}
