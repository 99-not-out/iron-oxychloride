// A closure is made a trait object by `as`, as any other value is: in a box,
// behind a reference, or counted.

use std::collections::HashMap;
use std::rc::Rc;

fn halve(level: i32) -> i32 {
    level / 2
}

struct Channel {
    name: &'static str,
    stage: Box<dyn Fn(i32) -> i32>,
}

fn chosen(louder: bool) -> Box<dyn Fn(i32) -> i32> {
    if louder {
        Box::new(|level| level + 6) as Box<dyn Fn(i32) -> i32>
    } else {
        Box::new(|level| level - 6)
    }
}

fn run(stage: &dyn Fn(i32) -> i32, level: i32) -> i32 {
    stage(level)
}

struct Fader(&'static str);

impl Drop for Fader {
    fn drop(&mut self) {
        println!("{} put away", self.0);
    }
}

fn main() {
    // the first of a row says what all of them are
    let chain = vec![
        Box::new(|level| level + 3) as Box<dyn Fn(i32) -> i32>,
        Box::new(|level| level * 2),
        Box::new(halve),
    ];
    let mut level = 10;
    for stage in &chain {
        level = stage(level);
    }
    println!("chain: {}", level);
    println!("sum: {}", chain.iter().map(|stage| stage(4)).sum::<i32>());

    // one that takes nothing, and one that gives nothing
    let fixed = Box::new(|| 48) as Box<dyn Fn() -> i32>;
    let said = Box::new(|what: &str| println!("desk: {}", what)) as Box<dyn Fn(&str)>;
    said("ready");
    println!("fixed: {}", fixed());

    // behind a reference: a closure, one written where it is cast, a function
    let trim = 4;
    let cut = |level: i32| level - trim;
    let lent = &cut as &dyn Fn(i32) -> i32;
    let written = &(|level: i32| level + trim) as &dyn Fn(i32) -> i32;
    let named = &halve as &dyn Fn(i32) -> i32;
    println!("lent: {} {} {}", lent(20), written(20), named(20));
    println!("run: {} {}", run(lent, 30), run(&halve as &dyn Fn(i32) -> i32, 30));

    // a row of pairs
    let table = [("cut", &cut as &dyn Fn(i32) -> i32), ("halve", &halve)];
    for (name, stage) in table.iter() {
        println!("{}: {}", name, stage(12));
    }

    // one that changes what it has, and one that can be called once
    let mut peak = 0;
    let mut meter = Box::new(|level: i32| {
        if level > peak {
            peak = level;
        }
        peak
    }) as Box<dyn FnMut(i32) -> i32>;
    meter(7);
    meter(3);
    println!("peak: {}", meter(5));
    let mut presses = 0;
    let mut press = || {
        presses += 1;
        presses
    };
    {
        let button = &mut press as &mut dyn FnMut() -> i32;
        button();
        println!("presses: {}", button());
    }
    let label = String::from("master");
    let take = Box::new(move || label) as Box<dyn FnOnce() -> String>;
    println!("taken: {}", take());

    // counted, in a map, in a struct, and as what a function gives
    let shared = Rc::new(|level: i32| level + 100) as Rc<dyn Fn(i32) -> i32>;
    let again = Rc::clone(&shared);
    println!("shared: {} {}", shared(1), again(2));
    let mut desk = HashMap::new();
    desk.insert("double", Box::new(|level: f64| level * 2.0) as Box<dyn Fn(f64) -> f64>);
    desk.insert("mute", Box::new(|_| 0.0));
    println!("desk: {} {}", desk["double"](1.5), desk["mute"](1.5));
    let channel = Channel { name: "vocals", stage: Box::new(|level| level + 1) as Box<dyn Fn(i32) -> i32> };
    println!("{}: {}", channel.name, (channel.stage)(9));
    println!("chosen: {} {}", chosen(true)(0), chosen(false)(0));

    // and a cast to the type that a value has already is still a cast
    let same = Box::new(halve) as Box<dyn Fn(i32) -> i32>;
    let same = same as Box<dyn Fn(i32) -> i32>;
    println!("same: {}", same(8));

    // which hands on the value that it was given, to be put away once
    let boxed = Box::new(Fader("boxed")) as Box<Fader>;
    let counted = Rc::new(Fader("counted")) as Rc<Fader>;
    let twin = Rc::clone(&counted);
    let plain = Fader("plain") as Fader;
    println!("{} {} {} {}", boxed.0, counted.0, plain.0, Rc::strong_count(&twin));
    let moved = boxed as Box<Fader>;
    println!("{}", moved.0);
    println!("{}", (Fader("passing") as Fader).0);
    drop(counted);
    println!("end");
}
