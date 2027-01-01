// A Pin: a pointer that promises that what it points to stays where it is.
// Everything that a program does with one shows the value, and nothing of where it is.

use std::ops::{Deref, DerefMut};
use std::pin::{pin, Pin};
use std::rc::Rc;
use std::sync::Arc;

#[derive(Debug, Clone, PartialEq)]
struct Gauge {
    label: String,
    level: u32,
}

impl Gauge {
    fn new(label: &str, level: u32) -> Gauge {
        Gauge {
            label: label.to_string(),
            level,
        }
    }

    // called on the pin itself
    fn raise(mut self: Pin<&mut Self>, by: u32) -> u32 {
        self.level += by;
        self.level
    }

    fn read(self: Pin<&Self>) -> String {
        format!("{} at {}", self.label, self.level)
    }

    // and what is called through it
    fn drain(&mut self) -> u32 {
        std::mem::take(&mut self.level)
    }

    fn twice(&self) -> u32 {
        self.level * 2
    }

    fn whole(self: Pin<Box<Self>>) -> String {
        format!("all of {}", self.label)
    }
}

// what has no fields to change in place: a number, an enum
trait Step {
    fn step(self: Pin<&mut Self>) -> bool;
    fn seen(self: Pin<&Self>) -> String;
    fn steps(mut self: Pin<&mut Self>, most: u32) -> u32 {
        let mut taken = 0;
        while taken < most && self.as_mut().step() {
            taken += 1;
        }
        taken
    }
}

impl Step for u32 {
    fn step(mut self: Pin<&mut Self>) -> bool {
        if *self == 0 {
            return false;
        }
        *self -= 1;
        true
    }

    fn seen(self: Pin<&Self>) -> String {
        format!("{} left", *self)
    }
}

#[derive(Debug)]
enum Lamp {
    Red,
    Amber { blinks: u8 },
    Green,
}

impl Step for Lamp {
    fn step(mut self: Pin<&mut Self>) -> bool {
        match *self {
            Lamp::Red => self.set(Lamp::Amber { blinks: 2 }),
            Lamp::Amber { blinks: 0 } => self.set(Lamp::Green),
            Lamp::Amber { ref mut blinks } => *blinks -= 1,
            Lamp::Green => return false,
        }
        true
    }

    fn seen(self: Pin<&Self>) -> String {
        format!("{:?}", *self)
    }
}

impl Step for Gauge {
    fn step(self: Pin<&mut Self>) -> bool {
        let gauge = self.get_mut();
        gauge.level = gauge.level.saturating_sub(40);
        gauge.level > 0
    }

    fn seen(self: Pin<&Self>) -> String {
        self.read()
    }
}

// a part of what is pinned, pinned
struct Pair<A, B> {
    first: A,
    second: B,
}

impl<A: Unpin, B: Unpin> Pair<A, B> {
    fn parts(self: Pin<&mut Self>) -> (Pin<&mut A>, Pin<&mut B>) {
        let this = self.get_mut();
        (Pin::new(&mut this.first), Pin::new(&mut this.second))
    }
}

impl<A: Step + Unpin, B: Step + Unpin> Step for Pair<A, B> {
    fn step(self: Pin<&mut Self>) -> bool {
        let (first, second) = self.parts();
        let one = first.step();
        let other = second.step();
        one || other
    }

    fn seen(self: Pin<&Self>) -> String {
        let this = self.get_ref();
        format!(
            "{} and {}",
            Pin::new(&this.first).seen(),
            Pin::new(&this.second).seen()
        )
    }
}

// one that is generic in the pointer
fn level<P>(gauge: &Pin<P>) -> u32
where
    P: Deref<Target = Gauge>,
{
    gauge.level
}

fn refill<P: DerefMut<Target = Gauge>>(gauge: &mut Pin<P>) {
    gauge.as_mut().raise(5);
}

struct Loud(&'static str);

impl Drop for Loud {
    fn drop(&mut self) {
        println!("{} is gone", self.0);
    }
}

/// What is in an Option that stays where it is.
fn within_an_option() {
    let mut level = Some(3);
    if let Some(mut inside) = Pin::new(&mut level).as_pin_mut() {
        *inside += 1;
    }
    println!("{:?} {:?}", level, Pin::new(&level).as_pin_ref());
    let mut name = Some(String::from("sump"));
    let mut pinned = Pin::new(&mut name);
    pinned.as_mut().as_pin_mut().unwrap().push('s');
    println!("{:?} {:#?}", pinned, pinned.as_ref().as_pin_ref());
    pinned.set(None);
    println!("{:?}", name);
    println!("{:?}", Pin::new(&mut name).as_pin_mut());
    println!("{:?}", vec![Pin::new(&7), Pin::new(&8)]);
}

fn main() {
    within_an_option();
    let mut gauge = Gauge::new("oil", 10);
    let mut held = Pin::new(&mut gauge);
    println!("{}", held.as_mut().raise(3));
    println!("{} {} {}", held.level, held.twice(), held.label.len());
    println!("{}", held.as_ref().read());
    held.level = 77;
    println!("{}", held.drain());
    held.set(Gauge::new("water", 1));
    println!("{:?}", held);
    println!("{}", held.raise(1));
    println!("{}", gauge.level);

    // a box that is pinned owns what it holds
    let mut boxed = Box::pin(Gauge::new("air", 100));
    println!("{}", boxed.as_mut().raise(1));
    println!("{}", level(&boxed));
    refill(&mut boxed);
    println!("{}", boxed.as_ref().read());
    boxed.level -= 6;
    println!("{} {}", boxed.as_mut().steps(9), boxed.label);
    let same = boxed.clone();
    println!("{}", same == boxed);
    println!("{}", boxed.whole());

    // numbers and variants are changed where they are
    let mut count = 3u32;
    let mut pinned = Pin::new(&mut count);
    println!("{} {}", pinned.as_mut().step(), pinned.as_ref().seen());
    println!("{}", pinned.as_mut().steps(10));
    *pinned = 12;
    println!("{}", *pinned + 1);
    pinned.set(8);
    println!("{count}");

    let mut lamp = Box::pin(Lamp::Red);
    while lamp.as_mut().step() {
        println!("{}", lamp.as_ref().seen());
    }

    let mut pair = pin!(Pair {
        first: 2u32,
        second: Lamp::Amber { blinks: 0 }
    });
    println!("{}", pair.as_ref().seen());
    println!("{}", pair.as_mut().steps(5));
    println!("{}", pair.as_ref().seen());

    // an object, pinned
    let mut row: Vec<Pin<Box<dyn Step>>> = vec![
        Box::pin(2u32),
        Box::pin(Lamp::Amber { blinks: 1 }),
        Box::pin(Gauge::new("ink", 100)),
    ];
    for one in row.iter_mut() {
        let taken = one.as_mut().steps(4);
        println!("{} after {}", one.as_ref().seen(), taken);
    }
    row[0] = Box::pin(Lamp::Red);
    println!("{}", row[0].as_mut().step());
    println!("{}", row[0].as_ref().seen());

    // what is shared
    let shared = Rc::pin(Gauge::new("gas", 4));
    let again = Pin::clone(&shared);
    println!("{} {}", again.as_ref().read(), level(&shared));
    let arc: Pin<Arc<u32>> = Arc::pin(9);
    println!("{}", *arc);

    // in and out
    let plain: Box<Gauge> = Pin::into_inner(Box::pin(Gauge::new("sand", 6)));
    println!("{}", plain.label);
    let back: Pin<Box<Gauge>> = plain.into();
    println!("{:?}", back);
    let from = Box::into_pin(Box::new(5i64));
    println!("{from} {from:?}");

    let mut none: Pin<Box<u32>> = Default::default();
    *none += 2;
    println!("{none} {:?}", Pin::<Rc<String>>::default());

    // one of an object, by a cast
    let steps = [
        Box::pin(3u32) as Pin<Box<dyn Step>>,
        Box::pin(Gauge::new("cast", 1)),
    ];
    println!("{}", steps.len());

    // an Option of one, as a slot has it
    let mut slot: Option<Pin<Box<dyn Step>>> = Some(Box::pin(1u32));
    while let Some(one) = slot.as_mut() {
        if !one.as_mut().step() {
            println!("empty now");
            slot = None;
        }
    }

    // it is dropped as what it holds is
    let mut loud = Box::pin(Loud("the first"));
    loud.set(Loud("the second"));
    println!("set");
    drop(loud);
    let _kept = pin!(Loud("the last"));
    println!("done");
}
