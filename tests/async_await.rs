// `async` and `.await`: what runs when, and what a function that waits can
// have in it. The executor is the program's own.

use std::cell::{Cell, RefCell};
use std::collections::HashMap;
use std::future::Future;
use std::pin::{pin, Pin};
use std::rc::Rc;
use std::task::{Context, Poll, Waker};

// gives way a number of times before it is ready
struct Pause(u32);

impl Future for Pause {
    type Output = ();

    fn poll(mut self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<()> {
        if self.0 == 0 {
            Poll::Ready(())
        } else {
            self.0 -= 1;
            cx.waker().wake_by_ref();
            Poll::Pending
        }
    }
}

thread_local! {
    static POLLS: Cell<u32> = const { Cell::new(0) };
}

fn run<F: Future>(future: F) -> F::Output {
    let mut future = pin!(future);
    let mut cx = Context::from_waker(Waker::noop());
    let mut polls = 0;
    loop {
        polls += 1;
        if let Poll::Ready(value) = future.as_mut().poll(&mut cx) {
            POLLS.set(polls);
            return value;
        }
    }
}

async fn nothing() {}

async fn add(a: i32, b: i32) -> i32 {
    a + b
}

async fn slowly(n: i32) -> i32 {
    println!("  begin {n}");
    Pause(1).await;
    println!("  end {n}");
    n * 10
}

async fn sum(upto: i32) -> i32 {
    let mut total = 0;
    for n in 1..=upto {
        total += slowly(n).await;
    }
    total
}

// every way out of a loop, and out of the function
async fn hunt(rows: &[Vec<i32>], wanted: i32) -> Option<(usize, usize)> {
    let mut looked = 0;
    let found = 'rows: loop {
        for (y, row) in rows.iter().enumerate() {
            let mut x = 0;
            while x < row.len() {
                Pause((x % 2) as u32).await;
                looked += 1;
                if row[x] < 0 {
                    x += 1;
                    continue;
                }
                if row[x] == 99 {
                    println!("  gave up after {looked}");
                    return None;
                }
                if row[x] == wanted {
                    break 'rows Some((y, x));
                }
                x += 1;
            }
            if row.is_empty() {
                continue;
            }
        }
        break None;
    };
    println!("  looked at {looked}");
    found
}

async fn parse(text: &str) -> Result<i32, String> {
    Pause(1).await;
    text.trim()
        .parse::<i32>()
        .map_err(|e| format!("{text:?}: {e}"))
}

async fn parse_all(texts: &[&str]) -> Result<Vec<i32>, String> {
    let mut numbers = Vec::new();
    for text in texts {
        numbers.push(parse(text).await?);
    }
    Ok(numbers)
}

// waits in the middle of expressions
async fn mixed(n: i32) -> String {
    let pair = (add(n, 1).await, slowly(n).await);
    let list = [add(pair.0, pair.1).await, n, add(n, n).await];
    let text = format!("{}-{:?}-{}", add(1, 2).await, list, slowly(7).await);
    let picked = if add(n, 0).await > 2 && slowly(0).await == 0 {
        "big"
    } else {
        "small"
    };
    match add(n, 1).await {
        0 => format!("none {text}"),
        m if m == add(n, 1).await => format!("{picked} {m} {text}"),
        _ => unreachable!(),
    }
}

// one that calls itself has to be put in a box
fn tree(depth: u32) -> Pin<Box<dyn Future<Output = u32>>> {
    Box::pin(async move {
        if depth == 0 {
            Pause(1).await;
            return 1;
        }
        tree(depth - 1).await + tree(depth - 1).await
    })
}

struct Counter {
    hits: u32,
    names: HashMap<String, u32>,
}

impl Counter {
    async fn hit(&mut self, name: &str) -> u32 {
        self.hits += 1;
        let seen = self.names.entry(name.to_string()).or_insert(0);
        Pause(1).await;
        *seen += self.hits;
        *seen
    }

    async fn total(&self) -> u32 {
        let mut total = 0;
        let mut names: Vec<_> = self.names.iter().collect();
        names.sort();
        for (name, n) in names {
            Pause(1).await;
            println!("  {name} {n}");
            total += n;
        }
        total
    }

    async fn into_hits(self) -> u32 {
        Pause(2).await;
        self.hits
    }
}

async fn halves(mut x: f64) -> f64 {
    let mut steps = 0.0;
    while x > 1.0 {
        x /= 2.0;
        Pause(1).await;
        steps += 1.0;
    }
    steps + x / 0.0
}

fn main() {
    run(nothing());
    println!("{}", run(add(2, 3)));
    println!("polls {}", POLLS.get());

    // nothing is done before it is polled
    let waiting = slowly(4);
    println!("made");
    println!("{}", run(waiting));
    println!("polls {}", POLLS.get());
    println!("{}", run(sum(3)));
    println!("polls {}", POLLS.get());

    let rows = [vec![1, -2, 3], vec![4, 5], vec![6, 99]];
    println!("{:?}", run(hunt(&rows, 5)));
    println!("{:?}", run(hunt(&rows, 7)));
    println!("{:?}", run(hunt(&rows[..2], 7)));

    println!("{:?}", run(parse_all(&["1", " 22 ", "-3"])));
    println!("{:?}", run(parse_all(&["1", "two", "3"])));
    println!("polls {}", POLLS.get());
    println!("{}", run(mixed(3)));
    println!("{}", run(mixed(1)));
    println!("{}", run(tree(5)));

    let mut counter = Counter {
        hits: 0,
        names: HashMap::new(),
    };
    run(async {
        println!("{}", counter.hit("a").await);
        println!("{}", counter.hit("b").await);
        println!("{}", counter.hit("a").await);
        println!("{}", counter.total().await);
    });
    println!("{}", run(counter.into_hits()));
    println!("{}", run(halves(9.0)));

    // blocks: what they take, and what they give
    let log = RefCell::new(Vec::new());
    let mut n = 1;
    let block = async {
        log.borrow_mut().push(n);
        Pause(1).await;
        n += 1;
        log.borrow_mut().push(n);
        n * 2
    };
    println!("{}", run(block));
    println!("{n} {:?}", log.borrow());
    let name = String::from("moved");
    let block = async move { name.len() };
    println!("{}", run(block));
    let outcome: Result<i32, std::num::ParseIntError> = run(async {
        let a = "4".parse::<i32>()?;
        Pause(1).await;
        let b = "x".parse::<i32>()?;
        Ok(a + b)
    });
    println!("{outcome:?}");

    // closures that give futures, and a list of them
    let shared = Rc::new(Cell::new(0));
    let bump = |by: i32| {
        let shared = shared.clone();
        async move {
            let before = shared.get();
            Pause(by as u32).await;
            shared.set(before + by);
            shared.get()
        }
    };
    println!("{} {}", run(bump(2)), run(bump(3)));
    let mut all: Vec<_> = (1..4).map(bump).collect();
    for future in all.drain(..) {
        print!("{} ", run(future));
    }
    println!("{}", shared.get());
}
