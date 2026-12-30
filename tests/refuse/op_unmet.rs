// An operator is a trait: `a + b` asks that the type of `a` implements
// `Add` of the type of `b`. Where the type has no impl of the trait at all,
// the operator cannot be applied to it; where it has one, and not for what
// is on the right, the two cannot be added.

use std::collections::HashSet;
use std::ops::{Add, Neg, Shl};
use std::time::{Duration, Instant};

struct Plank {
    length: u32,
}

#[derive(Clone, Copy)]
struct Batten {
    width: u32,
}

impl Add for Batten {
    type Output = Batten;
    fn add(self, other: Batten) -> Batten {
        Batten { width: self.width + other.width }
    }
}

impl Add<u32> for Batten {
    type Output = Batten;
    fn add(self, more: u32) -> Batten {
        Batten { width: self.width + more }
    }
}

impl Neg for Batten {
    type Output = Batten;
    fn neg(self) -> Batten {
        self
    }
}

impl Shl<u8> for Batten {
    type Output = Batten;
    fn shl(self, by: u8) -> Batten {
        Batten { width: self.width << by }
    }
}

fn main() {
    let plank = Plank { length: 6 };
    let other = Plank { length: 8 };
    let batten = Batten { width: 2 };
    let name = String::from("oak");
    let started = Instant::now();
    let pause = Duration::from_secs(1);
    let seen: HashSet<u8> = HashSet::new();

    // no impl of the trait for the type on the left
    let a = plank + other;
    let b = "ash" + "elm";
    let c = true + false;
    let d = vec![1u8] + vec![2u8];
    let e = seen | seen;
    let f = 'a' - 'b';
    let g = (1, 2) * (3, 4);

    // the type has the trait, and not for what is on the right
    let h = 1 + "ash";
    let i = 2.5 * 2;
    let j = 7u8 / 2.0;
    let k = batten + 1.5;
    let l = batten + "ash";
    let m = started - 5;
    let n = 3i64 % true;

    // shifts
    let o = 1.5 << 2;
    let p = 1 << 2.5;
    let q = batten << 300u32;
    let r = pause >> 1;

    // the operators that take one value
    let s = -plank;
    let t = !plank;
    let u = -7u8;
    let v = !1.5;
    let w = -name;
    let x = !batten;

    // the operators that assign
    let mut count = 4i32;
    let mut text = String::new();
    let mut plank = Plank { length: 1 };
    let mut wide = Batten { width: 1 };
    let mut when = Instant::now();
    plank += 1;
    wide += wide;
    count += 1.5;
    count -= "ash";
    count <<= 1.5;
    count &= true;
    text += 5;
    text -= "ash";
    when += 5;
    when *= 2;

    // two numbers that are not of one type: what is on the right does not
    // fit, and the one cannot be added to the other
    let wide_count = 9i64;
    let small = 3u8;
    let ratio = 1.5f32;
    let y = count + wide_count;
    let z = small * 3u32;
    let aa = ratio - 2.5f64;
    let ab = small & 1u16;
    count -= wide_count;
    let ac = &count + wide_count;
    let ad = pause * 2.5;

    // a number that nothing gave a type, with one of the other kind
    let af = 1 + 2.5;
    let ag = 2.5 + 1;
    let ah = 1 - 2.5;
    let ai = 2.5 * 1;
    let ae = started - 0.5;

    println!("{}", plank.length + pause.as_secs() as u32);
}
