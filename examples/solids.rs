// solids.rs -- traits.
//
// A trait of yours becomes generic functions, one for each method, and an
// `impl` for a struct becomes methods on them:
//
//   trait Solid { fn volume(&self) -> f64; }     (defgeneric solid.volume (self))
//   impl Solid for Cube { ... }                  (defmethod solid.volume ((self cube)) ...)
//
// This file is plain Rust, and `rustc solids.rs` builds it. Compile it with
// C-c C-k, then open examples/solids.lisp, where Lisp joins in.

use std::fmt;
use std::ops::Add;

// ------------------------------------------------------------------ a trait

trait Solid {
    fn volume(&self) -> f64;
    fn name(&self) -> String;

    // A default method: every implementation has it, and may replace it.
    fn describe(&self) -> String {
        format!("{} of volume {:.2}", self.name(), self.volume())
    }
}

struct Sphere {
    radius: f64,
}

struct Brick {
    width: f64,
    depth: f64,
    height: f64,
}

impl Solid for Sphere {
    fn volume(&self) -> f64 {
        4.0 / 3.0 * 3.141592653589793 * self.radius * self.radius * self.radius
    }

    fn name(&self) -> String {
        String::from("sphere")
    }
}

impl Solid for Brick {
    fn volume(&self) -> f64 {
        self.width * self.depth * self.height
    }

    fn name(&self) -> String {
        String::from("brick")
    }

    fn describe(&self) -> String {
        format!("a {}x{}x{} brick", self.width, self.depth, self.height)
    }
}

// A trait of yours can be implemented for a type that is not yours.
impl Solid for f64 {
    fn volume(&self) -> f64 {
        *self
    }

    fn name(&self) -> String {
        String::from("lump")
    }
}

// ----------------------------------------------------------- trait objects

fn shelf() -> Vec<Box<dyn Solid>> {
    vec![
        Box::new(Sphere { radius: 1.0 }),
        Box::new(Brick { width: 2.0, depth: 3.0, height: 1.0 }),
        Box::new(0.5),
    ]
}

fn total_volume(solids: &[Box<dyn Solid>]) -> f64 {
    solids.iter().map(|s| s.volume()).sum()
}

fn largest(solids: &[Box<dyn Solid>]) -> &dyn Solid {
    let mut best = &solids[0];
    for s in solids {
        if s.volume() > best.volume() {
            best = s;
        }
    }
    best.as_ref()
}

fn label(solid: &dyn Solid) -> String {
    format!("[{}]", solid.describe())
}

// -------------------------------------- the standard library's own traits

#[derive(Debug, Clone, Copy, PartialEq, PartialOrd)]
struct Money {
    pence: i64,
}

impl fmt::Display for Money {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        write!(f, "${}.{:02}", self.pence / 100, self.pence % 100)
    }
}

impl Add for Money {
    type Output = Money;

    fn add(self, other: Money) -> Money {
        Money { pence: self.pence + other.pence }
    }
}

impl From<i64> for Money {
    fn from(pounds: i64) -> Money {
        Money { pence: pounds * 100 }
    }
}

struct Countdown {
    from: u32,
}

impl Iterator for Countdown {
    type Item = u32;

    fn next(&mut self) -> Option<u32> {
        if self.from == 0 {
            None
        } else {
            self.from -= 1;
            Some(self.from + 1)
        }
    }
}

fn main() {
    let solids = shelf();
    for s in solids.iter() {
        println!("{}", label(s.as_ref()));
    }
    println!("total volume {:.2}", total_volume(&solids));
    println!("the largest is the {}", largest(&solids).name());

    let price = Money { pence: 1250 } + Money::from(3);
    let tip: Money = 2.into();
    println!("{} + {} = {}, and {}", price, tip, price + tip, price > tip);

    let odd: Vec<u32> = Countdown { from: 7 }.filter(|n| n % 2 == 1).collect();
    println!("{:?}", odd);
}
