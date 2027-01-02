// `AssertUnwindSafe` is a type: it can be held, looked into and called.
use std::future::{Future, ready};
use std::panic::{self, AssertUnwindSafe, UnwindSafe, catch_unwind};
use std::pin::pin;
use std::task::{Context, Waker};

struct Watch<F> {
    task: AssertUnwindSafe<F>,
    turns: u32,
}

impl<F: FnMut() -> u32> Watch<F> {
    fn new(task: F) -> Self {
        Watch {
            task: AssertUnwindSafe(task),
            turns: 0,
        }
    }

    fn turn(&mut self) -> Option<u32> {
        self.turns += 1;
        let task = AssertUnwindSafe(&mut self.task.0);
        catch_unwind(move || {
            let AssertUnwindSafe(task) = { task };
            task()
        })
        .ok()
    }
}

fn held<T: UnwindSafe>(what: T) -> T {
    what
}

struct Once<F>(F);

impl<F: FnOnce() -> u32> Once<F> {
    fn go(self) -> u32 {
        (self.0)() + 1
    }
}

fn main() {
    panic::set_hook(Box::new(|_| ()));
    let mut left = 2;
    let caught = catch_unwind(AssertUnwindSafe(|| {
        left -= 1;
        left
    }));
    println!("{caught:?} {left}");

    let mut left = 2_u32;
    let mut watch = Watch::new(move || {
        left = left.checked_sub(1).expect("none left");
        left
    });
    println!(
        "{:?} {:?} {:?} {}",
        watch.turn(),
        watch.turn(),
        watch.turn(),
        watch.turns
    );

    let mut log = held(AssertUnwindSafe(vec!["fore"]));
    log.push("aft");
    println!("{} {:?} {:?}", log.len(), *log, log.0);
    let boxed: Box<dyn FnOnce() -> usize> = Box::new(AssertUnwindSafe(move || log.len()));
    println!("{}", boxed());

    println!("{}", Once(AssertUnwindSafe(|| 9)).go());
    let mut depth = AssertUnwindSafe(5);
    *depth += 1;
    depth.0 *= 2;
    println!("{depth:?} {:?}", AssertUnwindSafe::<u8>::default());
    let soon = pin!(AssertUnwindSafe(ready(4)));
    println!("{:?}", soon.poll(&mut Context::from_waker(Waker::noop())));
}
