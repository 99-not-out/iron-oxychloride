// Two copies of a value have nothing to do with one another: what is changed
// in the one is not changed in the other, however deep in it that is.

use std::cell::Cell;
use std::marker::PhantomData;
use std::mem::{ManuallyDrop, MaybeUninit};
use std::num::Wrapping;

#[derive(Clone, Copy, Debug, PartialEq)]
struct Mark {
    east: i32,
    north: i32,
}

#[derive(Clone, Copy, Debug)]
struct Leg {
    from: Mark,
    to: Mark,
    tides: [u8; 3],
    by: (Mark, char),
}

#[derive(Clone, Copy, Debug)]
enum Order {
    Hold,
    Steer(Mark),
    Turn { port: bool, legs: [Leg; 2] },
}

#[derive(Clone, Copy, Debug)]
struct Pair<T> {
    first: T,
    second: T,
}

// Copy whatever T is, as no derive makes it
#[derive(Debug)]
struct Berth<T> {
    number: u32,
    of: PhantomData<T>,
}

impl<T> Clone for Berth<T> {
    fn clone(&self) -> Self {
        *self
    }
}

impl<T> Copy for Berth<T> {}

#[derive(Debug)]
struct Buoy {
    lit: bool,
    at: Mark,
}

impl Clone for Buoy {
    fn clone(&self) -> Buoy {
        *self
    }
}

impl Copy for Buoy {}

#[derive(Clone, Copy)]
struct Watch<'a> {
    count: &'a Cell<u32>,
    names: &'a Vec<String>,
    step: u32,
    how: fn(u32) -> u32,
}

#[derive(Clone, Copy, Debug)]
struct Nothing;

const HOME: Leg = Leg {
    from: Mark { east: 0, north: 0 },
    to: Mark { east: 1, north: 1 },
    tides: [1, 2, 3],
    by: (Mark { east: 5, north: 5 }, 'h'),
};

impl Leg {
    fn moved(mut self, by: i32) -> Leg {
        self.from.east += by;
        self.by.0.north += by;
        self.tides[0] = 99;
        self
    }
    fn end(&self) -> Mark {
        self.to
    }
}

fn twice(mut pair: Pair<Mark>) -> i32 {
    pair.first.east *= 2;
    pair.second = pair.first;
    pair.second.north = -1;
    pair.first.east + pair.first.north + pair.second.north
}

fn structs() {
    let leg = HOME;
    let mut other = leg;
    other.to.north = 7;
    other.tides[2] = 0;
    other.by.1 = 'x';
    println!("{leg:?}\n{other:?}");
    println!("{:?} {:?}", leg.moved(10).from, leg.from);
    println!("{:?} {}", leg.moved(3).by, HOME.tides[0]);
    let mut end = leg.end();
    end.east = -4;
    println!("{end:?} {:?}", leg.to);
    let turned = Leg {
        tides: [0; 3],
        ..leg
    };
    let mut from = turned;
    from.from.north = 12;
    println!("{:?} {:?} {:?}", turned.from, from.from, leg.from);
    let pair = Pair {
        first: leg.to,
        second: leg.from,
    };
    println!("{} {pair:?}", twice(pair));
}

fn enums() {
    let first = Order::Turn {
        port: true,
        legs: [HOME, HOME.moved(1)],
    };
    let mut second = first;
    if let Order::Turn { port, legs } = &mut second {
        *port = false;
        legs[1].to.east = 40;
        legs[0].tides[1] = 41;
    }
    for order in [first, second, Order::Hold] {
        match order {
            Order::Hold => println!("hold"),
            Order::Steer(mark) => println!("steer {mark:?}"),
            Order::Turn { port, legs } => println!("{port} {:?} {:?}", legs[1].to, legs[0].tides),
        }
    }
    let steer = Order::Steer(Mark { east: 3, north: 4 });
    let mut again = steer;
    if let Order::Steer(mark) = &mut again {
        mark.east = 30;
    }
    println!("{steer:?} {again:?}");
}

fn rows_and_options() {
    let row = [HOME.to; 3];
    let mut other = row;
    other[1].east = 8;
    println!("{row:?}\n{other:?}");
    let grid = [[1u8, 2], [3, 4]];
    let mut turned = grid;
    turned[1][0] = 9;
    println!("{grid:?} {turned:?}");
    let maybe = Some(HOME.to);
    let mut sure = maybe;
    if let Some(mark) = &mut sure {
        mark.north = 6;
    }
    println!("{maybe:?} {sure:?}");
    let number = Some(4);
    let mut more = number;
    if let Some(n) = more.as_mut() {
        *n += 1;
    }
    println!("{number:?} {more:?} {:?}", None::<Mark>);
    let fine: Result<(Mark, u8), [Mark; 1]> = Ok((HOME.to, 1));
    let mut bad = fine;
    if let Ok((mark, n)) = &mut bad {
        mark.east = 2;
        *n = 3;
    }
    println!("{fine:?} {bad:?}");
    bad = Err([HOME.to]);
    let mut worse = bad;
    if let Err(marks) = &mut worse {
        marks[0].north = 50;
    }
    println!("{bad:?} {worse:?}");
    let marks = vec![HOME.from, HOME.to];
    let mut first = marks[0];
    first.east = 77;
    let all: Vec<Mark> = marks
        .iter()
        .copied()
        .map(|mut m| {
            m.north -= 1;
            m
        })
        .collect();
    println!("{first:?} {marks:?} {all:?}");
}

fn written_out() {
    let berth = Berth::<String> {
        number: 4,
        of: PhantomData,
    };
    let mut next = berth;
    next.number += 1;
    println!("{} {}", berth.number, next.number);
    let buoy = Buoy {
        lit: true,
        at: HOME.to,
    };
    let mut dark = buoy;
    dark.lit = false;
    dark.at.east = 6;
    println!("{buoy:?} {dark:?} {:?}", buoy.clone().at);
}

fn what_is_shared() {
    let count = Cell::new(0);
    let names = vec!["kelp".to_string()];
    let watch = Watch {
        count: &count,
        names: &names,
        step: 1,
        how: |n| n * 2,
    };
    let mut other = watch;
    other.step = 5;
    for each in [watch, other, watch] {
        each.count.set(each.count.get() + (each.how)(each.step));
    }
    println!(
        "{} {} {}",
        count.get(),
        std::ptr::eq(watch.names, other.names),
        watch.step
    );
    let (one, two) = (Nothing, Nothing);
    println!("{one:?} {two:?}");
}

fn in_other_types() {
    let kept = ManuallyDrop::new(HOME.to);
    let mut other = kept;
    other.east = 21;
    println!("{:?} {:?}", *kept, *other);
    let count = Wrapping(250u8);
    let mut more = count;
    more += 10;
    println!("{count} {more}");
    let place = MaybeUninit::new(HOME.to);
    let mut there = place;
    unsafe {
        there.assume_init_mut().north = 33;
        println!("{:?} {:?}", place.assume_init(), there.assume_init());
    }
    let cell = Cell::new(HOME.to);
    let mut out = cell.get();
    out.east = 90;
    println!("{:?} {out:?}", cell.get());
}

fn in_closures() {
    let mut mark = HOME.to;
    let mut ahead = move || {
        mark.east += 1;
        mark
    };
    println!("{:?} {:?}", ahead(), ahead());
    mark.north = 0;
    println!("{mark:?} {:?}", ahead());
}

fn main() {
    structs();
    enums();
    rows_and_options();
    written_out();
    what_is_shared();
    in_other_types();
    in_closures();
}
