// What a Box holds is taken out of it by `*`. Where the Box is in no
// variable, having just been made or handed back, the value it held is the
// one that was taken: it is moved once, and dropped once.

use std::rc::Rc;

struct Flare(&'static str);

impl Drop for Flare {
    fn drop(&mut self) {
        println!("  {} burns out", self.0);
    }
}

struct Link {
    flare: Flare,
    next: Option<Box<Link>>,
}

struct Chain {
    head: Option<Box<Link>>,
    length: usize,
}

impl Chain {
    fn new() -> Chain {
        Chain { head: None, length: 0 }
    }

    fn push(&mut self, name: &'static str) {
        let next = self.head.take();
        self.head = Some(Box::new(Link { flare: Flare(name), next }));
        self.length += 1;
    }

    // the usual way to write it
    fn pop(&mut self) -> Option<Flare> {
        let link = *self.head.take()?;
        self.head = link.next;
        self.length -= 1;
        Some(link.flare)
    }
}

enum Signal {
    One(Flare),
    Both(Box<Signal>, Box<Signal>),
}

fn boxed(name: &'static str) -> Box<Flare> {
    Box::new(Flare(name))
}

fn pair(left: &'static str, right: &'static str) -> Box<Signal> {
    Box::new(Signal::Both(Box::new(Signal::One(Flare(left))), Box::new(Signal::One(Flare(right)))))
}

fn seen(flare: Flare) -> usize {
    println!("  {} is seen", flare.0);
    flare.0.len()
}

fn sighted(signal: Signal) -> usize {
    match signal {
        Signal::One(flare) => seen(flare),
        Signal::Both(left, right) => sighted(*left) + sighted(*right),
    }
}

struct Tag {
    shared: Rc<String>,
}

fn main() {
    println!("popping");
    let mut chain = Chain::new();
    chain.push("red");
    chain.push("green");
    chain.push("white");
    while let Some(flare) = chain.pop() {
        println!("  {} is next, {} left", flare.0, chain.length);
    }
    println!("{}", chain.pop().is_none());

    println!("a Box just made");
    let one = *Box::new(Flare("amber"));
    println!("  {}", one.0);
    let two = *boxed("blue");
    println!("  {}", two.0);
    drop(one);
    println!("{}", seen(*boxed("violet")));
    let row = vec![*boxed("first"), *boxed("second")];
    println!("{}", row.len());
    drop(row);

    println!("a Box handed back");
    let kept = Some(boxed("orange"));
    let out = *kept.unwrap();
    println!("  {}", out.0);
    let nested = Box::new(Box::new(Flare("pink")));
    let inner = **nested;
    println!("  {}", inner.0);
    let twice = **Box::new(boxed("grey"));
    println!("  {}", twice.0);

    println!("taken apart");
    match *pair("port", "starboard") {
        Signal::Both(left, _) => println!("{}", sighted(*left)),
        Signal::One(flare) => println!("  only {}", flare.0),
    }
    println!("{}", sighted(*pair("fore", "aft")));
    if let Signal::Both(_, right) = *pair("high", "low") {
        println!("{}", sighted(*right));
    }

    println!("counted");
    let name = Rc::new(String::from("buoy"));
    let tagged = Some(Box::new(Tag { shared: Rc::clone(&name) }));
    let tag = *tagged.unwrap();
    println!("{} {}", tag.shared, Rc::strong_count(&name));
    drop(tag);
    println!("{}", Rc::strong_count(&name));
    let made = *Box::new(Tag { shared: Rc::clone(&name) });
    println!("{}", Rc::strong_count(&name));
    drop(made);
    println!("{}", Rc::strong_count(&name));

    println!("a place in a Box just made");
    let lit = &mut *Box::new(5);
    *lit += 1;
    println!("{}", lit);
    println!("the end");
}
