// Futures where traits are: `async fn` in a trait, `impl Future` that a method
// returns, futures behind a `dyn`, and traits over every future there is.

use std::collections::{BTreeMap, VecDeque};
use std::fmt::Display;
use std::future::{poll_fn, ready, Future, IntoFuture};
use std::pin::{pin, Pin};
use std::task::{Context, Poll, Waker};

/// Not ready yet, as many times as it says.
struct Pause(u32);

impl Future for Pause {
    type Output = ();

    fn poll(mut self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<()> {
        if self.0 == 0 {
            return Poll::Ready(());
        }
        self.0 -= 1;
        cx.waker().wake_by_ref();
        Poll::Pending
    }
}

/// What the future gives, and how often it was polled for it.
fn finish<F: IntoFuture>(future: F) -> (F::Output, usize) {
    let mut future = pin!(future.into_future());
    let mut cx = Context::from_waker(Waker::noop());
    let mut polls = 0;
    loop {
        polls += 1;
        if let Poll::Ready(value) = future.as_mut().poll(&mut cx) {
            return (value, polls);
        }
    }
}

// --- a trait with methods that wait

trait Depot {
    async fn stock(&self, part: &str) -> Option<u32>;
    async fn take(&mut self, part: &str, count: u32) -> Result<u32, String>;

    // one that is written with the others, and that an impl may replace
    async fn take_all(&mut self, parts: &[&str]) -> Result<u32, String> {
        let mut total = 0;
        for part in parts {
            let there = self.stock(part).await.unwrap_or(0);
            total += self.take(part, there).await?;
        }
        Ok(total)
    }
}

#[derive(Default)]
struct Shelf {
    parts: BTreeMap<String, u32>,
}

impl Depot for Shelf {
    async fn stock(&self, part: &str) -> Option<u32> {
        Pause(1).await;
        self.parts.get(part).copied()
    }

    async fn take(&mut self, part: &str, count: u32) -> Result<u32, String> {
        Pause(2).await;
        let left = self
            .parts
            .get_mut(part)
            .ok_or_else(|| format!("no {part}"))?;
        if *left < count {
            return Err(format!("{left} of {part}, and {count} wanted"));
        }
        *left -= count;
        Ok(count)
    }
}

struct Endless;

impl Depot for Endless {
    async fn stock(&self, _: &str) -> Option<u32> {
        None
    }

    async fn take(&mut self, _: &str, count: u32) -> Result<u32, String> {
        Ok(count)
    }

    async fn take_all(&mut self, parts: &[&str]) -> Result<u32, String> {
        Ok(parts.len() as u32 * 1000)
    }
}

async fn empty<D: Depot>(mut depot: D, parts: &[&str]) -> String {
    match depot.take_all(parts).await {
        Ok(n) => format!("took {n}"),
        Err(why) => format!("failed: {why}"),
    }
}

// --- one whose methods say that they return a future

trait Gauge {
    type Unit: Display;
    fn read(&self, times: u32) -> impl Future<Output = Self::Unit> + Send;
}

struct Steady(f64);
struct Counting;

impl Gauge for Steady {
    type Unit = f64;
    fn read(&self, times: u32) -> impl Future<Output = f64> + Send {
        ready(self.0 * f64::from(times))
    }
}

impl Gauge for Counting {
    type Unit = String;
    async fn read(&self, times: u32) -> String {
        let mut marks = String::new();
        for _ in 0..times {
            Pause(1).await;
            marks.push('|');
        }
        marks
    }
}

async fn show(gauge: &impl Gauge) -> String {
    let (one, three) = (gauge.read(1).await, gauge.read(3).await);
    format!("{one} {three}")
}

// --- futures behind a `dyn`

type Job<'a> = Pin<Box<dyn Future<Output = u32> + Send + 'a>>;

trait Step {
    fn run<'a>(&'a self, input: u32) -> Job<'a>;
}

struct Double;
struct Plus {
    amount: u32,
}

impl Step for Double {
    fn run<'a>(&'a self, input: u32) -> Job<'a> {
        Box::pin(async move { input * 2 })
    }
}

impl Step for Plus {
    fn run<'a>(&'a self, input: u32) -> Job<'a> {
        Box::pin(async move {
            Pause(self.amount).await;
            input + self.amount
        })
    }
}

async fn through(steps: &[Box<dyn Step>], mut value: u32) -> u32 {
    for step in steps {
        value = step.run(value).await;
    }
    value
}

/// Each job in its turn, until all are done: which were done in which round.
fn in_rounds(jobs: Vec<Job<'_>>) -> Vec<(usize, u32)> {
    let mut cx = Context::from_waker(Waker::noop());
    let mut waiting: VecDeque<Job> = jobs.into();
    let mut done = Vec::new();
    let mut round = 0;
    while !waiting.is_empty() {
        round += 1;
        for _ in 0..waiting.len() {
            let mut job = waiting.pop_front().unwrap();
            match job.as_mut().poll(&mut cx) {
                Poll::Ready(value) => done.push((round, value)),
                Poll::Pending => waiting.push_back(job),
            }
        }
    }
    done
}

// --- a trait for whatever is a future

struct Mapped<F, G> {
    future: F,
    change: Option<G>,
}

impl<F: Future + Unpin, G: FnOnce(F::Output) -> T + Unpin, T> Future for Mapped<F, G> {
    type Output = T;

    fn poll(mut self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<T> {
        match Pin::new(&mut self.future).poll(cx) {
            Poll::Ready(value) => {
                let change = self.change.take().expect("polled after it was done");
                Poll::Ready(change(value))
            }
            Poll::Pending => Poll::Pending,
        }
    }
}

trait FutureMore: Future + Sized {
    fn mapped<T, G: FnOnce(Self::Output) -> T>(self, change: G) -> Mapped<Self, G> {
        Mapped {
            future: self,
            change: Some(change),
        }
    }

    fn boxed<'a>(self) -> Pin<Box<dyn Future<Output = Self::Output> + 'a>>
    where
        Self: 'a,
    {
        Box::pin(self)
    }
}

impl<F: Future> FutureMore for F {}

async fn slowly(n: u32) -> u32 {
    Pause(n).await;
    n
}

// --- what is made into a future by an `.await`

struct Order {
    what: &'static str,
    count: u32,
}

impl IntoFuture for Order {
    type Output = String;
    type IntoFuture = Pin<Box<dyn Future<Output = String>>>;

    fn into_future(self) -> Self::IntoFuture {
        Box::pin(async move {
            Pause(self.count).await;
            format!("{} x {}", self.count, self.what)
        })
    }
}

// --- the two of them, or whichever is first

async fn both<A: Future, B: Future>(a: A, b: B) -> (A::Output, B::Output) {
    let (mut a, mut b) = (pin!(a), pin!(b));
    let (mut from_a, mut from_b) = (None, None);
    poll_fn(move |cx| {
        if from_a.is_none() {
            if let Poll::Ready(value) = a.as_mut().poll(cx) {
                from_a = Some(value);
            }
        }
        if from_b.is_none() {
            if let Poll::Ready(value) = b.as_mut().poll(cx) {
                from_b = Some(value);
            }
        }
        match (from_a.take(), from_b.take()) {
            (Some(x), Some(y)) => Poll::Ready((x, y)),
            (x, y) => {
                (from_a, from_b) = (x, y);
                Poll::Pending
            }
        }
    })
    .await
}

async fn first<T>(mut futures: Vec<Pin<Box<dyn Future<Output = T> + '_>>>) -> (usize, T) {
    poll_fn(|cx| {
        for (i, future) in futures.iter_mut().enumerate() {
            if let Poll::Ready(value) = future.as_mut().poll(cx) {
                return Poll::Ready((i, value));
            }
        }
        Poll::Pending
    })
    .await
}

// --- what is given to a function that waits for what it makes

async fn on_each<F, Fut>(numbers: &[u32], work: F) -> u32
where
    F: Fn(u32) -> Fut,
    Fut: Future<Output = u32>,
{
    let mut total = 0;
    for n in numbers {
        total += work(*n).await;
    }
    total
}

async fn on_log(mut note: impl AsyncFnMut(&str) -> usize) -> usize {
    note("begun").await;
    note("over").await
}

fn main() {
    let mut shelf = Shelf::default();
    shelf.parts.insert("bolt".to_string(), 7);
    shelf.parts.insert("nut".to_string(), 5);
    println!("{:?}", finish(shelf.take("bolt", 2)));
    println!("{:?}", finish(shelf.take("bolt", 9)));
    println!("{:?}", finish(empty(shelf, &["bolt", "nut"])));
    println!("{:?}", finish(empty(Shelf::default(), &["bolt"])));
    println!("{:?}", finish(empty(Endless, &["bolt", "nut"])));

    println!("{:?}", finish(show(&Steady(1.25))));
    println!("{:?}", finish(show(&Counting)));

    let steps: Vec<Box<dyn Step>> = vec![
        Box::new(Double),
        Box::new(Plus { amount: 3 }),
        Box::new(Double),
    ];
    println!("{:?}", finish(through(&steps, 5)));
    let jobs = (0..4).map(|n| -> Job<'_> {
        if n % 2 == 0 {
            Box::pin(slowly(4 - n))
        } else {
            steps[1].run(n)
        }
    });
    println!("{:?}", in_rounds(jobs.collect()));

    println!(
        "{:?}",
        finish(
            slowly(2)
                .boxed()
                .mapped(|n| n + 1)
                .mapped(|n| format!("<{n}>"))
        )
    );
    println!(
        "{:?}",
        finish(async { ready('a').mapped(|c| c as u32).await + slowly(1).await })
    );
    println!(
        "{:?}",
        finish(async {
            Order {
                what: "tea",
                count: 2,
            }
            .await
        })
    );
    println!(
        "{:?}",
        finish(Order {
            what: "milk",
            count: 0
        })
    );

    let name = String::from("name");
    println!("{:?}", finish(both(slowly(3), async { name.len() })));
    println!("{:?}", finish(both(both(slowly(1), slowly(2)), ready("x"))));
    println!(
        "{:?}",
        finish(first(vec![
            Box::pin(slowly(3)),
            slowly(1).boxed(),
            ready(9).boxed()
        ]))
    );

    let scale = 10;
    println!(
        "{:?}",
        finish(on_each(
            &[1, 2, 3],
            |n| async move { slowly(n).await * scale }
        ))
    );
    println!("{:?}", finish(on_each(&[1, 2, 3], slowly)));
    let mut log = Vec::new();
    let noted = on_log(async |line: &str| {
        Pause(1).await;
        log.push(format!("{name}: {line}"));
        log.len()
    });
    println!("{:?}", finish(noted));
    println!("{log:?}");
}
