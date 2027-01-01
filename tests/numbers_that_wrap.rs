//! `Wrapping` and `Saturating` of std::num: numbers whose operators cut off
//! what does not fit, or stop at the nearest that does.

use std::collections::{BTreeMap, HashSet};
use std::fmt::{Debug, Display};
use std::num::{Saturating, Wrapping};
use std::ops::{Add, Mul};

type Turns = Wrapping<u8>;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord, Default)]
struct Dial {
    turns: Turns,
    strain: Saturating<i16>,
}

struct Mixer {
    state: Wrapping<u64>,
}

impl Mixer {
    fn feed(&mut self, byte: u8) {
        self.state ^= Wrapping(u64::from(byte));
        self.state *= 0x100000001b3;
        self.state += self.state << 7;
        self.state ^= self.state >> 11;
    }
}

fn twice<T: Add<Output = T> + Copy>(x: T) -> T {
    x + x
}

fn power<T: Mul<Output = T> + Copy>(x: T, n: u32) -> T {
    (1..n).fold(x, |so_far, _| so_far * x)
}

fn by_reference(a: &Wrapping<i32>, b: &Wrapping<i32>) -> Wrapping<i32> {
    a - b
}

fn shown<T: Display + Debug>(x: T) -> String {
    format!("{x} {x:?} {x:>6}|{x:<6}|{x:+}")
}

fn before_zero() -> Saturating<i8> {
    -Saturating(1)
}

const FULL: Turns = Wrapping(u8::MAX);

fn main() {
    // what each operator makes of what does not fit
    let (a, b) = (Wrapping(250u8), Wrapping(10u8));
    println!("{} {} {} {} {}", a + b, b - a, a * b, a / b, a % b);
    println!("{} {} {} {} {}", a & b, a | b, a ^ b, !a, -b);
    println!("{} {} {} {}", a << 1, a << 9, a >> 3, a >> 11);
    let (a, b) = (Saturating(250u8), Saturating(10u8));
    println!("{} {} {} {} {}", a + b, b - a, a * b, a / b, a % b);
    println!("{} {} {} {}", a & b, a | b, a ^ b, !a);

    // the least of a signed type has no opposite
    let least = Wrapping(i8::MIN);
    println!(
        "{} {} {} {}",
        -least,
        least / Wrapping(-1),
        least % Wrapping(-1),
        least - Wrapping(1)
    );
    println!("{} {} {}", least * Wrapping(-1), least >> 2, !least);
    let least = Saturating(i8::MIN);
    println!(
        "{} {} {}",
        -least,
        least / Saturating(-1),
        least - Saturating(1)
    );
    println!("{} {}", least * Saturating(-3), least * Saturating(3));

    // the operators that assign take the number itself as well
    let mut n = Wrapping(200u8);
    n += 100;
    n += Wrapping(1);
    n -= &50;
    n *= &Wrapping(3);
    n /= 2;
    n %= 100;
    n |= 0b1000;
    n &= 0b1100;
    n ^= 1;
    n <<= 3;
    n >>= 1;
    println!("{n}");
    let mut s = Saturating(-100i8);
    s -= 100;
    s += Saturating(1);
    s *= 2;
    s /= Saturating(3);
    println!("{s} {}", s.0);

    // shown as the number that is in it, wherever it is
    println!("{}", shown(Wrapping(-7i32)));
    println!("{}", shown(Saturating(7u64)));
    println!(
        "{:#x} {:08b} {:o} {:X} {:05}",
        FULL,
        Wrapping(5u8),
        FULL,
        Saturating(-1i8),
        Wrapping(-42)
    );
    println!("{:?} {:#?}", vec![Some(FULL), None], (Saturating(3), 'c'));
    let dial = Dial {
        turns: Wrapping(3),
        strain: Saturating(-4),
    };
    println!("{dial:?} {:?} {}", Dial::default(), dial > Dial::default());

    // generic code, references, and what is read out of one
    println!("{} {}", twice(Wrapping(200u8)), twice(Saturating(200u8)));
    println!(
        "{} {}",
        power(Wrapping(3u16), 20),
        power(Saturating(3u16), 20)
    );
    println!("{}", by_reference(&Wrapping(i32::MIN), &Wrapping(1)));
    let Wrapping(inner) = by_reference(&Wrapping(5), &Wrapping(7));
    println!("{inner} {}", Wrapping(1.5f32).0);
    match FULL {
        Wrapping(0) => println!("none"),
        Wrapping(n @ 200..) => println!("{n} is many"),
        other => println!("{other}"),
    }

    // in collections, and gone through
    let all: Vec<Turns> = (100..104).map(Wrapping).collect();
    let sum: Turns = all.iter().sum();
    let product: Turns = all.iter().copied().product();
    println!("{sum} {product} {:?}", all.iter().max());
    let full = [Saturating(200u8), Saturating(100)];
    let held: Saturating<u8> = full.iter().sum();
    println!("{held}");
    let set: HashSet<Turns> = all.iter().map(|&n| n + FULL - FULL).collect();
    println!("{} {}", set.len(), set.contains(&Wrapping(101)));
    let mut tally = BTreeMap::new();
    for word in ["fore", "aft", "fore"] {
        *tally.entry(word).or_insert(Wrapping(254u8)) += 1;
    }
    println!("{tally:?}");

    // changed where it is, through a reference and in a row
    let mut kept = Wrapping(254u8);
    let before = kept;
    let lent = &mut kept;
    *lent += 3;
    *lent <<= 1;
    println!("{kept} {before}");
    let mut row = [Saturating(1i8), Saturating(-90), before_zero()];
    for n in row.iter_mut() {
        *n *= 2;
    }
    row[0] -= row[1];
    println!("{row:?}");

    let mut mixer = Mixer {
        state: Wrapping(0xcbf29ce484222325),
    };
    "capstan".bytes().for_each(|byte| mixer.feed(byte));
    println!("{:016x}", mixer.state);
}
