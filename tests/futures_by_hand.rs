// Futures without `async`: types of the program's that are polled, what the
// library has to make one with, and an executor that is woken.

use std::cell::{Cell, RefCell};
use std::collections::VecDeque;
use std::future::{self, Future, IntoFuture};
use std::pin::{pin, Pin};
use std::rc::Rc;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{Arc, Mutex};
use std::task::{ready, Context, Poll, Wake, Waker};

// one that is ready after it was asked a few times
struct Countdown {
    left: u32,
    name: &'static str,
}

impl Future for Countdown {
    type Output = String;

    fn poll(mut self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<String> {
        if self.left == 0 {
            return Poll::Ready(format!("{} lifts off", self.name));
        }
        println!("{} {}", self.name, self.left);
        self.left -= 1;
        cx.waker().wake_by_ref();
        Poll::Pending
    }
}

// one that holds another, and does something to what that gives
struct Then<F, G> {
    first: F,
    after: Option<G>,
}

impl<F, G, T> Future for Then<F, G>
where
    F: Future + Unpin,
    G: FnOnce(F::Output) -> T + Unpin,
{
    type Output = T;

    fn poll(mut self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<T> {
        let value = ready!(Pin::new(&mut self.first).poll(cx));
        let after = self.after.take().expect("polled again");
        Poll::Ready(after(value))
    }
}

// two at once, each until it is done
struct Both<A: Future, B: Future> {
    a: Pin<Box<A>>,
    b: Pin<Box<B>>,
    got: (Option<A::Output>, Option<B::Output>),
}

impl<A, B> Future for Both<A, B>
where
    A: Future,
    B: Future,
    A::Output: Unpin,
    B::Output: Unpin,
{
    type Output = (A::Output, B::Output);

    fn poll(self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<Self::Output> {
        let this = self.get_mut();
        if this.got.0.is_none() {
            if let Poll::Ready(value) = this.a.as_mut().poll(cx) {
                this.got.0 = Some(value);
            }
        }
        if this.got.1.is_none() {
            if let Poll::Ready(value) = this.b.as_mut().poll(cx) {
                this.got.1 = Some(value);
            }
        }
        match (this.got.0.take(), this.got.1.take()) {
            (Some(a), Some(b)) => Poll::Ready((a, b)),
            (a, b) => {
                this.got = (a, b);
                Poll::Pending
            }
        }
    }
}

fn both<A: Future, B: Future>(a: A, b: B) -> Both<A, B> {
    Both {
        a: Box::pin(a),
        b: Box::pin(b),
        got: (None, None),
    }
}

// what can be made a future
struct Ticket(u32);

impl IntoFuture for Ticket {
    type Output = u32;
    type IntoFuture = future::Ready<u32>;

    fn into_future(self) -> Self::IntoFuture {
        future::ready(self.0 * 10)
    }
}

// a waker that counts
struct Bell {
    rung: AtomicUsize,
}

impl Wake for Bell {
    fn wake(self: Arc<Self>) {
        self.rung.fetch_add(1, Ordering::SeqCst);
    }
}

fn block_on<F: IntoFuture>(future: F) -> F::Output {
    let bell = Arc::new(Bell {
        rung: AtomicUsize::new(0),
    });
    let waker = Waker::from(bell.clone());
    let mut cx = Context::from_waker(&waker);
    let mut future = pin!(future.into_future());
    let mut polls = 1;
    loop {
        match future.as_mut().poll(&mut cx) {
            Poll::Ready(value) => {
                println!(
                    "({} polls, {} rings)",
                    polls,
                    bell.rung.load(Ordering::SeqCst)
                );
                return value;
            }
            Poll::Pending => polls += 1,
        }
    }
}

// a queue of tasks, each of which puts itself back in it when it is woken
type Queue = Arc<Mutex<VecDeque<Arc<Task>>>>;

struct Task {
    id: usize,
    future: Mutex<Option<Pin<Box<dyn Future<Output = ()> + Send>>>>,
    queue: Queue,
}

impl Wake for Task {
    fn wake(self: Arc<Self>) {
        self.wake_by_ref();
    }

    fn wake_by_ref(self: &Arc<Self>) {
        println!("wake {}", self.id);
        self.queue.lock().unwrap().push_back(self.clone());
    }
}

struct Steps {
    id: usize,
    left: usize,
    log: Arc<Mutex<Vec<String>>>,
}

impl Future for Steps {
    type Output = ();

    fn poll(mut self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<()> {
        let line = format!("{}:{}", self.id, self.left);
        self.log.lock().unwrap().push(line);
        if self.left == 0 {
            return Poll::Ready(());
        }
        self.left -= 1;
        cx.waker().clone().wake();
        Poll::Pending
    }
}

fn run(futures: Vec<Pin<Box<dyn Future<Output = ()> + Send>>>) {
    let queue: Queue = Arc::new(Mutex::new(VecDeque::new()));
    for (id, future) in futures.into_iter().enumerate() {
        let task = Arc::new(Task {
            id,
            future: Mutex::new(Some(future)),
            queue: queue.clone(),
        });
        queue.lock().unwrap().push_back(task);
    }
    loop {
        let Some(task) = queue.lock().unwrap().pop_front() else {
            break;
        };
        let waker = Waker::from(task.clone());
        let mut cx = Context::from_waker(&waker);
        let mut slot = task.future.lock().unwrap();
        if let Some(mut future) = slot.take() {
            if future.as_mut().poll(&mut cx).is_pending() {
                *slot = Some(future);
            }
        }
    }
}

// what is ready, and what never is, of either type
fn either(now: bool) -> Box<dyn Future<Output = &'static str> + Unpin> {
    if now {
        Box::new(future::ready("now"))
    } else {
        Box::new(future::pending())
    }
}

fn parsed(text: &str) -> Poll<Result<i32, std::num::ParseIntError>> {
    Poll::Ready(text.parse::<i32>())
}

fn doubled(text: &str) -> Result<Poll<i32>, std::num::ParseIntError> {
    let value = parsed(text)?;
    Ok(value.map(|n| n * 2))
}

fn main() {
    println!(
        "{}",
        block_on(Countdown {
            left: 2,
            name: "one"
        })
    );
    let length = Then {
        first: Countdown {
            left: 1,
            name: "two",
        },
        after: Some(|s: String| s.len()),
    };
    println!("{}", block_on(length));
    println!(
        "{:?}",
        block_on(both(
            Countdown { left: 1, name: "x" },
            Countdown { left: 3, name: "y" }
        ))
    );
    println!("{}", block_on(Ticket(4)));
    println!("{}", block_on(future::ready(5)));

    // a closure that is polled
    let seen = Rc::new(Cell::new(0));
    let count = seen.clone();
    let polled = future::poll_fn(move |cx| {
        count.set(count.get() + 1);
        if count.get() < 3 {
            cx.waker().wake_by_ref();
            Poll::Pending
        } else {
            Poll::Ready(count.get() * 100)
        }
    });
    println!("{} {}", block_on(polled), seen.get());

    // without an executor
    let mut cx = Context::from_waker(Waker::noop());
    let mut now = either(true);
    println!("{:?}", Pin::new(&mut now).poll(&mut cx));
    println!("{:?}", Pin::new(&mut either(false)).poll(&mut cx));
    let mut by_ref = Countdown {
        left: 1,
        name: "lent",
    };
    {
        let mut lent = &mut by_ref;
        println!("{:?}", Pin::new(&mut lent).poll(&mut cx));
    }
    println!("{:?}", Pin::new(&mut by_ref).poll(&mut cx));

    // tasks that take turns
    let log = Arc::new(Mutex::new(Vec::new()));
    run(vec![
        Box::pin(Steps {
            id: 0,
            left: 1,
            log: log.clone(),
        }),
        Box::pin(Steps {
            id: 1,
            left: 2,
            log: log.clone(),
        }),
        Box::pin(future::ready(())),
    ]);
    println!("{}", log.lock().unwrap().join(" "));

    // what a Poll is asked
    let ready: Poll<u8> = Poll::Ready(7);
    let pending: Poll<u8> = Poll::Pending;
    println!("{:?} {:?} {}", ready, pending, ready == Poll::Ready(7));
    println!("{} {}", ready.is_ready(), pending.is_pending());
    println!("{:?} {:?}", ready.map(|n| n + 1), pending.map(|n| n + 1));
    println!("{:?} {:?}", doubled("21"), doubled("x").is_err());
    println!("{:?}", parsed("4").map_ok(|n| n + 1));
    println!("{:?}", parsed("-").map_err(|e| e.to_string()));
    println!("{}", Poll::from(3) > pending.map(i32::from));

    // wakers, and which wakes the same
    let bell = Arc::new(Bell {
        rung: AtomicUsize::new(0),
    });
    let waker: Waker = bell.clone().into();
    let again = waker.clone();
    println!(
        "{} {}",
        waker.will_wake(&again),
        waker.will_wake(Waker::noop())
    );
    println!("{}", Arc::strong_count(&bell));
    again.wake();
    waker.wake_by_ref();
    println!(
        "{} {}",
        bell.rung.load(Ordering::SeqCst),
        Arc::strong_count(&bell)
    );
    drop(waker);
    println!("{}", Arc::strong_count(&bell));

    // it is dropped halfway with what it holds
    struct Noisy(Rc<RefCell<Vec<&'static str>>>, &'static str);
    impl Drop for Noisy {
        fn drop(&mut self) {
            self.0.borrow_mut().push(self.1);
        }
    }
    impl Future for Noisy {
        type Output = ();
        fn poll(self: Pin<&mut Self>, _: &mut Context<'_>) -> Poll<()> {
            self.0.borrow_mut().push("polled");
            Poll::Pending
        }
    }
    let heard = Rc::new(RefCell::new(vec![]));
    let mut noisy: Pin<Box<dyn Future<Output = ()>>> = Box::pin(Noisy(heard.clone(), "dropped"));
    let _ = noisy.as_mut().poll(&mut cx);
    noisy = Box::pin(Noisy(heard.clone(), "the other"));
    drop(noisy);
    println!("{:?}", heard.borrow());
    println!("{:?} {:?}", std::future::pending::<String>(), std::future::ready(2));
}
