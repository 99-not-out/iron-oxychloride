// Channels: what one thread sends another receives, in the order it was
// sent, until every sender has gone.

use std::error::Error;
use std::sync::mpsc::{self, Receiver, RecvTimeoutError, Sender, SyncSender, TryRecvError};
use std::thread;
use std::time::Duration;

#[derive(Debug)]
enum Wire {
    Word(String),
    Count(u32),
    Stop,
}

struct Parcel(&'static str);

impl Drop for Parcel {
    fn drop(&mut self) {
        println!("the {} parcel is thrown away", self.0);
    }
}

// A sender that is handed to a function goes when the function is over.
fn dictate(line: Sender<Wire>, words: &[&str]) {
    for word in words {
        line.send(Wire::Word(word.to_string())).unwrap();
    }
    line.send(Wire::Count(words.len() as u32)).unwrap();
}

fn tally(inbox: &Receiver<u64>) -> u64 {
    let mut sum = 0;
    while let Ok(n) = inbox.try_recv() {
        sum += n;
    }
    sum
}

// That nothing more will come is an error like any other, to a `?`.
fn two_more(inbox: &Receiver<u64>) -> Result<u64, Box<dyn Error>> {
    let first = inbox.recv()?;
    Ok(first + inbox.recv()?)
}

fn fill(belt: SyncSender<u32>, upto: u32) {
    for n in 1..=upto {
        belt.send(n).unwrap();
    }
}

fn main() {
    // one thread sends, and this one receives
    let (tx, rx) = mpsc::channel();
    let clerk = thread::spawn(move || {
        for n in [3, 1, 4] {
            tx.send(n * 10).unwrap();
        }
    });
    println!("first: {}", rx.recv().unwrap());
    clerk.join().unwrap();
    println!("then: {:?} {:?}", rx.recv(), rx.recv());
    // the sender went with its thread: nothing more will come
    let closed = rx.recv();
    println!("after that: {:?}", closed);
    if let Err(e) = closed {
        println!("which is to say: {e}");
    }

    // a loop over the receiver ends when the last sender has gone
    let (line, office) = mpsc::channel();
    let second = line.clone();
    let last = line.clone();
    thread::spawn(move || dictate(line, &["arriving", "tuesday"])).join().unwrap();
    let other = thread::spawn(move || {
        dictate(second, &["send", "money"]);
    });
    other.join().unwrap();
    last.send(Wire::Stop).unwrap();
    drop(last);
    for wire in office {
        match wire {
            Wire::Word(word) => println!("word: {word}"),
            Wire::Count(n) => println!("({n} words)"),
            Wire::Stop => println!("stop"),
        }
    }

    // several senders at once: everything arrives, and what one of them sent
    // arrives in the order it sent it
    let (tx, rx) = mpsc::channel::<(usize, u64)>();
    let mut workers = Vec::new();
    for id in 0..4 {
        let tx = tx.clone();
        workers.push(thread::spawn(move || {
            for step in 1..=5u64 {
                tx.send((id, step * step)).unwrap();
            }
        }));
    }
    drop(tx);
    let mut sums = [0u64; 4];
    let mut latest = [0u64; 4];
    let mut in_order = true;
    let mut count = 0;
    for (id, value) in rx.iter() {
        in_order = in_order && value > latest[id];
        latest[id] = value;
        sums[id] += value;
        count += 1;
    }
    for worker in workers {
        worker.join().unwrap();
    }
    println!("{count} messages, each sender's in order: {in_order}; {:?}", sums);

    // try_recv does not wait
    let (tx, rx) = mpsc::channel();
    let empty = rx.try_recv();
    println!("{:?}", empty);
    for n in 7..=9u64 {
        tx.send(n).unwrap();
    }
    println!("{:?}, and the rest come to {}", rx.try_recv(), tally(&rx));
    drop(tx);
    let hung_up = rx.try_recv();
    for answer in [empty, hung_up] {
        match answer {
            Ok(n) => println!("got {n}"),
            Err(TryRecvError::Empty) => println!("nothing yet"),
            Err(TryRecvError::Disconnected) => println!("nobody is left to send"),
        }
    }
    println!("{} / {}", TryRecvError::Empty, TryRecvError::Disconnected);
    println!("{}", TryRecvError::Empty == TryRecvError::Disconnected);

    // what has been sent can be taken as it comes, without waiting for more
    let (tx, rx) = mpsc::channel();
    for word in ["ebb", "flow"] {
        tx.send(word).unwrap();
    }
    let waiting: Vec<&str> = rx.try_iter().collect();
    println!("{:?} and then {:?}", waiting, rx.try_iter().next());
    drop(tx);

    // recv_timeout waits so long and no longer
    let (tx, rx) = mpsc::channel::<&str>();
    println!("{:?}", rx.recv_timeout(Duration::from_millis(20)));
    let late = thread::spawn(move || {
        thread::sleep(Duration::from_millis(10));
        tx.send("at last").unwrap();
    });
    println!("{:?}", rx.recv_timeout(Duration::from_secs(10)));
    late.join().unwrap();
    match rx.recv_timeout(Duration::from_millis(20)) {
        Ok(word) => println!("{word}"),
        Err(RecvTimeoutError::Timeout) => println!("still waiting"),
        Err(RecvTimeoutError::Disconnected) => println!("they hung up"),
    }
    println!("{} / {}", RecvTimeoutError::Timeout, RecvTimeoutError::Disconnected);

    // sending to nobody fails
    let (tx, rx) = mpsc::channel();
    drop(rx);
    let refused = tx.send(String::from("is anyone there?"));
    println!("{:?} {}", refused, refused.is_err());
    if let Err(e) = refused {
        println!("{e}");
    }

    let (coins, purse) = mpsc::channel();
    for coin in [40, 2, 100] {
        coins.send(coin).unwrap();
    }
    drop(coins);
    println!("{:?}", two_more(&purse));
    match two_more(&purse) {
        Ok(sum) => println!("and {sum} more"),
        Err(e) => println!("and then: {e}"),
    }

    // a bounded channel holds so many, and its sender waits for room
    let (belt, packer) = mpsc::sync_channel(2);
    let filler = thread::spawn(move || fill(belt, 6));
    let mut packed = Vec::new();
    while let Ok(n) = packer.recv() {
        packed.push(n);
    }
    filler.join().unwrap();
    println!("packed {:?}", packed);

    let (belt, packer) = mpsc::sync_channel::<&str>(1);
    println!("{:?} {:?}", belt.try_send("first"), belt.try_send("second"));
    println!("{:?}", packer.recv());
    drop(packer);
    println!("{:?}", belt.try_send("third"));
    if let Err(e) = belt.try_send("fourth") {
        println!("{e}");
    }

    // how the ends of a channel are shown, and a refusal for want of room
    let (chute, bin) = mpsc::sync_channel(1);
    let (pipe, tank) = mpsc::channel::<u8>();
    println!("{:?} into {:?}, {:?} into {:?}", chute, bin, pipe, tank);
    chute.send('a').unwrap();
    match chute.try_send('b') {
        Err(full) => println!("{full}: {full:?}"),
        Ok(()) => println!("there was room after all"),
    }

    // with no room at all, a send waits until its message is taken
    let (hand, other) = mpsc::sync_channel(0);
    let giver = thread::spawn(move || {
        hand.send("the baton").unwrap();
        "given"
    });
    println!("{} {}", other.recv().unwrap(), giver.join().unwrap());

    // a message that nobody takes goes back to whoever was handing it over
    let (hand, other) = mpsc::sync_channel(0);
    let giver = thread::spawn(move || {
        let refused = hand.send(Parcel("unwanted"));
        println!("it came back: {}", refused.is_err());
    });
    thread::sleep(Duration::from_millis(100));
    drop(other);
    giver.join().unwrap();
    println!("the giver has gone home");

    // (it is not over before that: the giver is still holding on)
    let (hand, other) = mpsc::sync_channel(0);
    let (let_go, went) = mpsc::channel();
    let giver = thread::spawn(move || {
        hand.send("the second baton").unwrap();
        let_go.send("let go").unwrap();
    });
    thread::sleep(Duration::from_millis(100));
    println!("let go before it was taken? {}", went.try_recv().is_ok());
    println!("{}, and then: {}", other.recv().unwrap(), went.recv().unwrap());
    giver.join().unwrap();

    // and one that will not wait hands over only to a hand that is held out
    let (hand, other) = mpsc::sync_channel::<&str>(0);
    println!("to nobody: {:?}", hand.try_send("the baton"));
    let taker = thread::spawn(move || other.recv().unwrap());
    let mut offers = 1u64;
    while hand.try_send("the baton").is_err() {
        offers += 1;
        thread::yield_now();
    }
    println!("taken: {}, and it was offered at least once: {}", taker.join().unwrap(), offers > 0);

    // a sender can itself be sent: here, to say where the answer should go
    let (ask, asked) = mpsc::channel::<(u32, Sender<u32>)>();
    let squarer = thread::spawn(move || {
        for (n, answer) in asked {
            answer.send(n * n).unwrap();
        }
    });
    let (answer, answers) = mpsc::channel();
    for n in [2, 5, 9] {
        ask.send((n, answer.clone())).unwrap();
    }
    drop(ask);
    drop(answer);
    squarer.join().unwrap();
    println!("squares: {:?}", answers.iter().collect::<Vec<u32>>());

    // what is still in a channel when its receiver goes is dropped with it
    let (tx, rx) = mpsc::channel();
    tx.send(Parcel("first")).unwrap();
    tx.send(Parcel("second")).unwrap();
    let opened = rx.recv().unwrap();
    println!("opened the {} parcel", opened.0);
    drop(rx);
    println!("the office has shut");
    drop(opened);
    let lost = tx.send(Parcel("third")).is_err();
    println!("the third was refused: {lost}");
}
