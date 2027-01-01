// What a future holds, and when it lets go of it: at the end of a scope, when
// it is done, when it is dropped halfway, before it began, and in a panic.

use std::cell::RefCell;
use std::future::Future;
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::pin::{pin, Pin};
use std::rc::Rc;
use std::task::{Context, Poll, Waker};

#[derive(Clone)]
struct Log(Rc<RefCell<Vec<String>>>);

impl Log {
    fn say(&self, text: impl Into<String>) {
        self.0.borrow_mut().push(text.into());
    }

    fn held(&self, name: &'static str) -> Held {
        self.say(format!("+{name}"));
        Held {
            name,
            log: self.clone(),
        }
    }

    fn take(&self) -> String {
        self.0.borrow_mut().drain(..).collect::<Vec<_>>().join(" ")
    }
}

struct Held {
    name: &'static str,
    log: Log,
}

impl Drop for Held {
    fn drop(&mut self) {
        self.log.say(format!("-{}", self.name));
    }
}

struct Pause(bool);

impl Future for Pause {
    type Output = ();

    fn poll(mut self: Pin<&mut Self>, _: &mut Context<'_>) -> Poll<()> {
        if std::mem::replace(&mut self.0, true) {
            Poll::Ready(())
        } else {
            Poll::Pending
        }
    }
}

fn pause() -> Pause {
    Pause(false)
}

// polls at most `limit` times, and drops the future after that
fn run_for<F: Future>(limit: usize, future: F) -> Option<F::Output> {
    let mut future = pin!(future);
    let mut cx = Context::from_waker(Waker::noop());
    for _ in 0..limit {
        if let Poll::Ready(value) = future.as_mut().poll(&mut cx) {
            return Some(value);
        }
    }
    None
}

async fn give(held: Held) -> Held {
    pause().await;
    held
}

async fn work(log: Log, given: Held, fail: bool) -> Result<usize, String> {
    let a = log.held("a");
    let mut kept = Vec::new();
    for i in 0..3 {
        let _b = log.held("b");
        pause().await;
        if i == 1 {
            continue;
        }
        let c = give(log.held("c")).await;
        kept.push(c);
        let n = {
            let _d = log.held("d");
            pause().await;
            kept.len()
        };
        if fail && n == 2 {
            check(&log).await?;
        }
    }
    drop(given);
    match give(log.held("e")).await {
        e if e.name == "x" => pause().await,
        _ => {
            let _f = log.held("f");
            pause().await
        }
    }
    log.say(a.name);
    Ok(kept.len())
}

async fn check(log: &Log) -> Result<(), String> {
    let _inner = log.held("inner");
    pause().await;
    Err(String::from("failed"))
}

async fn unused(_first: Held, _: Held, last: Held) {
    pause().await;
    last.log.say("body");
}

async fn breaks(log: Log) {
    let _whole = log.held("whole");
    pause().await;
    let _second = log.held("second");
    panic!("in the middle");
}

fn main() {
    let log = Log(Rc::new(RefCell::new(Vec::new())));
    println!(
        "{:?}",
        run_for(99, work(log.clone(), log.held("given"), false))
    );
    println!("{}", log.take());
    println!(
        "{:?}",
        run_for(99, work(log.clone(), log.held("given"), true))
    );
    println!("{}", log.take());

    // dropped at each place that it waits at
    for limit in 0..14 {
        let result = run_for(limit, work(log.clone(), log.held("given"), limit % 2 == 1));
        println!("{limit} {result:?}: {}", log.take());
    }

    // never polled, and polled once
    drop(unused(log.held("x"), log.held("y"), log.held("z")));
    println!("{}", log.take());
    run_for(1, unused(log.held("x"), log.held("y"), log.held("z")));
    println!("{}", log.take());
    run_for(2, unused(log.held("x"), log.held("y"), log.held("z")));
    println!("{}", log.take());

    // what a block takes, and what it only refers to
    let (one, two) = (log.held("one"), log.held("two"));
    let block = async {
        let moved = one;
        pause().await;
        log.say(format!("{} {}", moved.name, two.name));
    };
    run_for(1, block);
    println!("{}", log.take());
    let block = async move {
        pause().await;
        two.log.say(two.name);
    };
    run_for(5, block);
    println!("{}", log.take());

    // a temporary lives as long as the statement that it is in
    run_for(9, async {
        let length = give(log.held("t")).await.name.len() + {
            pause().await;
            log.say("after");
            1
        };
        log.say(length.to_string());
        match (give(log.held("m")).await.name, 1) {
            (name, 1) => {
                pause().await;
                log.say(name);
            }
            _ => {}
        }
    });
    println!("{}", log.take());

    // a panic drops what is there, and the future can go no further
    let mut future = Box::pin(breaks(log.clone()));
    let mut cx = Context::from_waker(Waker::noop());
    println!("{:?}", future.as_mut().poll(&mut cx));
    println!("{}", log.take());
    let caught = catch_unwind(AssertUnwindSafe(|| future.as_mut().poll(&mut cx)));
    println!("{} {}", caught.is_err(), log.take());
    let caught = catch_unwind(AssertUnwindSafe(|| future.as_mut().poll(&mut cx)));
    println!("{:?}", caught.unwrap_err().downcast_ref::<&str>());
    drop(future);
    println!("[{}]", log.take());

    let mut done = Box::pin(async { 1 });
    println!("{:?}", done.as_mut().poll(&mut cx));
    let caught = catch_unwind(AssertUnwindSafe(|| done.as_mut().poll(&mut cx)));
    println!("{:?}", caught.unwrap_err().downcast_ref::<&str>());
}
