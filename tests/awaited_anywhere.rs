// An `.await` can be in any place that an expression can. Each of these stops
// there at least once, and goes on with what was worked out before it.

use std::future::Future;
use std::panic::Location;
use std::pin::{pin, Pin};
use std::task::{Context, Poll, Waker};

/// Gives `value`, when it has been polled once more than `waits`.
struct Later<T: Copy> {
    waits: u32,
    value: T,
}

impl<T: Copy + Unpin> Future for Later<T> {
    type Output = T;

    fn poll(mut self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<T> {
        if self.waits == 0 {
            return Poll::Ready(self.value);
        }
        self.waits -= 1;
        cx.waker().wake_by_ref();
        Poll::Pending
    }
}

fn later<T: Copy>(value: T) -> Later<T> {
    Later { waits: 1, value }
}

/// The value, and the number of times that it was polled.
fn run<F: Future>(future: F) -> (F::Output, u32) {
    let mut future = pin!(future);
    let mut cx = Context::from_waker(Waker::noop());
    let mut polls = 1;
    loop {
        match future.as_mut().poll(&mut cx) {
            Poll::Ready(value) => return (value, polls),
            Poll::Pending => polls += 1,
        }
    }
}

struct Crate(u32);

impl Drop for Crate {
    fn drop(&mut self) {
        println!("crate {} is dropped", self.0);
    }
}

impl Crate {
    #[track_caller]
    fn lifted(&self, by: u32) -> String {
        format!(
            "{} lifted by {by} at line {}",
            self.0,
            Location::caller().line()
        )
    }
}

#[track_caller]
fn stacked(below: Crate, between: u32, above: Crate) -> String {
    let line = Location::caller().line();
    format!("{} {between} {} at line {line}", below.0, above.0)
}

#[derive(Debug, Clone, Copy)]
struct Size {
    wide: u32,
    high: u32,
}

static mut TALLY: u32 = 1;

async fn in_calls() {
    println!(
        "{}",
        stacked(Crate(1), later(2).await, Crate(later(3).await))
    );
    println!("{}", Crate(later(4).await).lifted(later(5).await));
    let refused: Result<String, String> = async {
        let none: Result<u32, String> = Err("nobody is there".to_string());
        Ok(stacked(
            Crate(later(6).await),
            none? + later(1).await,
            Crate(7),
        ))
    }
    .await;
    println!("{refused:?}");

    let twice = |n: u32| n * 2;
    let most: fn(u32, u32) -> u32 = std::cmp::max;
    println!(
        "{} {}",
        twice(later(8).await),
        most(later(3).await, later(9).await)
    );
    println!(
        "{:?}",
        later("a b")
            .await
            .split(later(' ').await)
            .collect::<Vec<_>>()
    );
    println!(
        "{}",
        later(Some(1)).await.expect(later("there is one").await)
    );
    println!(
        "{:>wide$}|{}",
        later(7).await,
        later('x').await,
        wide = later(4).await
    );
    assert_eq!(later(7).await, 7, "{}", later("never said").await);
    assert!(later(1).await == 2 || later(2).await == 2 && later(true).await);
}

async fn in_what_is_made() {
    let size = Size {
        wide: later(1).await,
        ..Size {
            wide: 0,
            high: later(2).await,
        }
    };
    println!("{size:?} {}", (later(size).await).high);
    println!(
        "{:?} {:?}",
        vec![later(3).await; 2],
        [later(4).await, later(5).await]
    );
    println!(
        "{:?}",
        (
            later(6).await,
            [later('c').await; 3],
            (later(1).await..4).len()
        )
    );
    println!("{}", -(later(7).await) << later(2).await);
    println!("{}", *&later(8).await + unsafe { TALLY + later(1).await });
}

async fn in_places() {
    let mut row = [1, 2, 3];
    row[later(1).await] += later(10).await;
    *(&mut row[later(2).await]) = later(20).await;
    row[..later(2usize).await].reverse();
    println!("{row:?}");
    let mut size = later(Size { wide: 1, high: 1 }).await;
    size.high = later(5).await;
    (size.wide, row[0]) = (later(6).await, later(0).await);
    println!("{size:?} {row:?}");
}

async fn in_branches() -> u32 {
    let sign = if later(7).await > 5 {
        later('y').await
    } else {
        'n'
    };
    let arm = match later(7).await {
        n if n < later(7).await => "less",
        7 if later(false).await => "not this",
        1..=9 => later("this").await,
        _ => "more",
    };
    println!("{sign} {arm}");
    let Some(kept) = Some(later(4).await).filter(|n| n % 2 == 0) else {
        return later(0).await;
    };
    if let (Some(a), 'b') = (later(Some(kept)).await, later('b').await) {
        println!("{a}");
    }

    let mut left = 3;
    while later(left).await > 0 {
        left -= later(1).await;
        if left == 1 {
            continue;
        }
        println!("{left} left");
    }
    'rows: for row in 0..later(4).await {
        for column in later([1, 2, 3]).await {
            if row * column == later(4).await {
                println!("found at {row} {column}");
                break 'rows;
            }
            if column > row {
                continue 'rows;
            }
        }
    }
    let first = loop {
        left += later(3).await;
        if left > 7 {
            break left * later(2).await;
        }
    };
    let second = 'block: {
        if later(first).await == 18 {
            break 'block later(5).await;
        }
        6
    };
    return first + second + later(100).await;
}

fn main() {
    println!("{:?}", run(in_calls()));
    println!("{:?}", run(in_what_is_made()));
    println!("{:?}", run(in_places()));
    println!("{:?}", run(in_branches()));
}
