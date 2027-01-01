// What an `.await` is of has to be a future, or something that is made into one.

use std::future::Future;

struct Anchor;

fn wait_for<F: Future>(_: F) {}

async fn sound() {
    Anchor.await;
    (1u8, 'a').await;
    let found: Option<u8> = None;
    found.await;
}

async fn asked() -> u32 {
    let n: u32 = "3".parse()?;
    n
}

fn main() {
    wait_for(Anchor);
    wait_for(7u8);
}
