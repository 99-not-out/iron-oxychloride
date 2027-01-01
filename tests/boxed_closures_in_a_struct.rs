// A struct that holds something it calls, `F: Fn() -> T`, holds a Box of a
// closure as well as the closure itself, or a reference to one: the impls that
// ask for no more than that it can be called are for all of them.

use std::fmt;

struct Mould<T, F> {
    pour: F,
    spare: Vec<T>,
}

// (nothing is asked of F here)
impl<T, F> Mould<T, F> {
    fn new(pour: F) -> Mould<T, F> {
        Mould {
            pour,
            spare: Vec::new(),
        }
    }
}

impl<T: Clone, F: Fn() -> T> Mould<T, F> {
    fn cast(&mut self) -> T {
        let made = self.spare.pop().unwrap_or_else(|| (self.pour)());
        self.spare.push(made.clone());
        made
    }
    fn lend(&self) -> Lent<'_, T, F> {
        Lent {
            from: self,
            held: Some(Box::new((self.pour)())),
        }
    }
    fn twice(&self) -> (T, T) {
        both(&self.pour)
    }
}

fn both<T, F: Fn() -> T>(pour: F) -> (T, T) {
    (pour(), pour())
}

struct Lent<'a, T: Clone, F: Fn() -> T> {
    from: &'a Mould<T, F>,
    held: Option<Box<T>>,
}

impl<'a, T: Clone, F: Fn() -> T> Drop for Lent<'a, T, F> {
    fn drop(&mut self) {
        println!("given back, {}", self.held.take().is_some());
    }
}

impl<'a, T: Clone + fmt::Debug, F: Fn() -> T> fmt::Debug for Lent<'a, T, F> {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("Lent").field("held", &self.held).finish()
    }
}

type Pour = Box<dyn Fn() -> Spoon + Send + Sync>;

#[derive(Clone, Debug, PartialEq)]
struct Spoon(u8);

#[derive(Debug)]
struct Drawer<'a> {
    first: Lent<'a, Spoon, Pour>,
}

// The same of a trait's, of one that changes as it is called, and of one that
// takes something.
trait Press {
    fn press(&mut self, n: i32) -> i32;
}

struct Lever<F> {
    arm: F,
}

impl<F: FnMut(i32) -> i32> Press for Lever<F> {
    fn press(&mut self, n: i32) -> i32 {
        (self.arm)(n) + (self.arm)(n)
    }
}

fn press_all(all: &mut [Box<dyn Press>]) -> Vec<i32> {
    all.iter_mut().map(|p| p.press(10)).collect()
}

struct Bell<F: Fn(&str)> {
    ring: F,
}

impl<F: Fn(&str)> Drop for Bell<F> {
    fn drop(&mut self) {
        (self.ring)("dong");
    }
}

fn main() {
    let mut plain = Mould::new(|| 7);
    println!("{} {} {:?}", plain.cast(), plain.cast(), plain.twice());

    let pour: Pour = Box::new(|| Spoon(3));
    let mut boxed = Mould::new(pour);
    println!(
        "{:?} {:?} {}",
        boxed.cast(),
        boxed.twice(),
        boxed.spare.len()
    );
    {
        let drawer = Drawer {
            first: boxed.lend(),
        };
        println!("{:?} {}", drawer, drawer.first.from.spare.len());
    }

    let handle = || String::from("grip");
    let borrowed = Mould::new(&handle);
    println!("{:?} {:?}", borrowed.twice(), borrowed.lend());
    let object: &dyn Fn() -> String = &handle;
    println!("{:?}", Mould::new(object).twice());

    let mut total = 0;
    let adding: Box<dyn FnMut(i32) -> i32> = Box::new(move |n| {
        total += n;
        total
    });
    fn halve(n: i32) -> i32 {
        n / 2
    }
    let mut all: Vec<Box<dyn Press>> = vec![
        Box::new(Lever { arm: adding }),
        Box::new(Lever { arm: |n| n + 1 }),
        Box::new(Lever {
            arm: halve as fn(i32) -> i32,
        }),
    ];
    println!("{:?} {:?}", press_all(&mut all), press_all(&mut all));
    let mut seen = Vec::new();
    let mut note = |n| {
        seen.push(n);
        n
    };
    println!("{}", Lever { arm: &mut note }.press(4));
    println!("{seen:?}");

    let quiet: Box<dyn Fn(&str)> = Box::new(|sound| println!("({sound})"));
    let _quiet = Bell { ring: quiet };
    let _loud = Bell {
        ring: |sound: &str| println!("{}!", sound.to_uppercase()),
    };
    println!("end");
}
