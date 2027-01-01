// A closure that hands on a reference it finds outside, where a reference is
// wanted, is lent what that refers to and nothing of the variable. So it may be
// given back, and be an `async` block as well, without a `move`.

use std::future::Future;
use std::pin::{pin, Pin};
use std::task::{Context, Poll, Waker};

fn width(text: &str) -> usize {
    text.len()
}
fn total(row: &[u8]) -> usize {
    row.iter().map(|n| *n as usize).sum()
}

struct Line<'a> {
    text: &'a str,
}

fn measured<'a>(text: &'a str) -> Box<dyn Fn() -> usize + 'a> {
    Box::new(|| width(text) + text.len())
}
fn either<'a>(text: &'a str, other: &'a str) -> impl Fn(bool) -> usize + 'a {
    |first| width(if first { text } else { other })
}
fn held<'a>(text: &'a str) -> impl Fn() -> Line<'a> {
    || Line { text }
}
fn named<'a>(text: &'a str) -> impl Fn() -> String + 'a {
    || {
        let again: &str = text;
        let mut all: Vec<&str> = Vec::new();
        all.push(text);
        all.push(again);
        all.join("+")
    }
}
fn summed<'a>(row: &'a [u8; 3]) -> impl Fn() -> usize + 'a {
    || total(row) + (|| total(row))()
}

struct Wire {
    sent: Vec<u8>,
}

impl Wire {
    fn put(&mut self, bytes: &[u8]) -> usize {
        self.sent.extend(bytes);
        bytes.len()
    }
    fn write<'a>(&'a mut self, bytes: &'a [u8]) -> Pin<Box<dyn Future<Output = usize> + 'a>> {
        Box::pin(async {
            std::future::ready(()).await;
            self.put(bytes)
        })
    }
}

fn done<F: Future>(future: F) -> Option<F::Output> {
    let future = pin!(future);
    match future.poll(&mut Context::from_waker(Waker::noop())) {
        Poll::Ready(value) => Some(value),
        Poll::Pending => None,
    }
}

fn main() {
    let text = String::from("halyard");
    println!("{} {}", measured(&text)(), either(&text, "jib")(false));
    println!("{} {}", held(&text)().text, named(&text)());
    println!("{}", summed(&[1, 2, 3])());
    let mut wire = Wire { sent: vec![] };
    println!("{:?}", done(wire.write(&[5, 6])));
    println!(
        "{:?} {:?}",
        done(wire.write(text[..2].as_bytes())),
        wire.sent
    );
}
