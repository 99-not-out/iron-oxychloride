// A JoinHandle, and the Thread that it is for: which thread is which, how one
// is parked and woken, how they are shown, and what becomes of what a thread
// hands back when nobody joins it.

use std::sync::mpsc::{self, Sender};
use std::thread;
use std::time::{Duration, Instant};

// Something that says so when it is dropped, to whoever is listening.
struct Parcel {
    label: &'static str,
    gone: Sender<String>,
}

// A round of deliveries: whoever has it has the handles of its carriers.
struct Round {
    carriers: Vec<thread::JoinHandle<Parcel>>,
}

impl Drop for Parcel {
    fn drop(&mut self) {
        self.gone.send(format!("the {} parcel is gone", self.label)).ok();
    }
}

fn main() {
    // the first thread that a program starts is not its main thread
    let porter = thread::current().id();
    let first = thread::spawn(|| thread::current().id()).join().unwrap();
    println!("the first thread started is another: {}", first != porter);
    let second = thread::spawn(|| thread::current().id()).join().unwrap();
    println!("and the next is another again: {}", second != first && second != porter);

    // a handle is for the thread that it started, and can wake it
    let (tell, told) = mpsc::channel();
    let sleeper = thread::spawn(move || {
        tell.send(thread::current().id()).unwrap();
        let before = Instant::now();
        thread::park_timeout(Duration::from_secs(20));
        if before.elapsed() < Duration::from_secs(10) { "woken" } else { "left asleep" }
    });
    let inside = told.recv().unwrap();
    println!("the handle is for that thread: {}", sleeper.thread().id() == inside);
    sleeper.thread().unpark();
    println!("the sleeper was {}", sleeper.join().unwrap());

    // an unpark that comes first is not lost, and it is good for one park
    thread::current().unpark();
    let before = Instant::now();
    thread::park_timeout(Duration::from_secs(20));
    println!("parked, and went straight on: {}", before.elapsed() < Duration::from_secs(10));
    let before = Instant::now();
    thread::park_timeout(Duration::from_millis(80));
    println!("the next park waited: {}", before.elapsed() >= Duration::from_millis(60));

    // how they are shown
    let (go, wait) = mpsc::channel::<()>();
    let weaver = thread::Builder::new()
        .name(String::from("weaver"))
        .spawn(move || {
            wait.recv().ok();
            format!("{:?}", thread::current())
        })
        .unwrap();
    println!("{:?}", weaver);
    go.send(()).unwrap();
    println!("{}", weaver.join().unwrap());
    let dropped = thread::spawn(|| -> u8 { panic!("a dropped stitch") }).join();
    if let Err(why) = dropped {
        println!("it came to nothing: {:?}", why);
    }

    // What a thread hands back when nobody will join it is dropped all the
    // same: by the thread, if it is still at work when its handle goes.
    let (gone, heard) = mpsc::channel();
    let (go, wait) = mpsc::channel::<()>();
    let late = {
        let gone = gone.clone();
        thread::spawn(move || {
            wait.recv().ok();
            Parcel { label: "late", gone }
        })
    };
    drop(late);
    println!("nothing yet: {}", heard.try_recv().is_err());
    go.send(()).unwrap();
    let news = heard.recv_timeout(Duration::from_secs(10));
    println!("{}", news.unwrap_or(String::from("the late parcel was kept")));

    // And with the handle, if the thread was done first.
    let early = {
        let gone = gone.clone();
        thread::spawn(move || Parcel { label: "early", gone })
    };
    while !early.is_finished() {
        thread::yield_now();
    }
    println!("nothing yet: {}", heard.try_recv().is_err());
    drop(early);
    let news = heard.recv_timeout(Duration::from_secs(10));
    println!("{}", news.unwrap_or(String::from("the early parcel was kept")));

    // Handles that go with what they are in are dropped like any others.
    let mut round = Round { carriers: Vec::new() };
    for label in ["north", "south"] {
        let gone = gone.clone();
        round.carriers.push(thread::spawn(move || Parcel { label, gone }));
    }
    while !round.carriers.iter().all(|carrier| carrier.is_finished()) {
        thread::yield_now();
    }
    println!("nothing yet: {}", heard.try_recv().is_err());
    drop(round);
    for _ in 0..2 {
        let news = heard.recv_timeout(Duration::from_secs(10));
        println!("{}", news.unwrap_or(String::from("a parcel of the round was kept")));
    }
}
