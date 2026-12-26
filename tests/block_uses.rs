// A `use` may be written in a block. It holds for that block and what is in it, the
// items that the block declares among them: a type, a trait, a function, a constant,
// a static, an alias, a variant by its own name, a library item under another name.

use std::fmt;

mod locker {
    pub struct Oilskin {
        pub size: u8,
    }
    impl Oilskin {
        pub fn new(size: u8) -> Oilskin {
            Oilskin { size }
        }
        pub const SPARE: u8 = 1;
    }
    pub enum Knot {
        Bowline,
        Reef,
    }
    pub trait Stow {
        fn stow(&self) -> u8;
    }
    impl Stow for Oilskin {
        fn stow(&self) -> u8 {
            self.size
        }
    }
    pub const HOOKS: u8 = 4;
    pub static PEGS: u8 = 6;
    pub fn count() -> u8 {
        2
    }
    pub type Size = u8;
    pub fn pair<T: Copy>(a: T) -> (T, T) {
        (a, a)
    }
    pub struct Peg<T> {
        pub holds: T,
    }
}

fn kit() -> u8 {
    use locker::Oilskin;
    use locker::Stow;
    use locker::{count, pair, Knot, Peg, Size, HOOKS, PEGS};
    use std::collections::HashMap;
    use std::mem::swap as exchange;
    use Knot::Reef;

    let coat: Oilskin = Oilskin { size: 3 };
    let other = Oilskin::new(Oilskin::SPARE);
    let n: Size = count();
    let k = Reef;
    let m = match k {
        Knot::Bowline => 1,
        Reef => 2,
    };
    let (mut a, mut b) = pair(HOOKS);
    b += 1;
    exchange(&mut a, &mut b);
    let mut hung: HashMap<&str, Peg<Size>> = HashMap::new();
    hung.insert("lamp", Peg { holds: 7 });
    let Oilskin { size } = other;
    fn folded(o: &Oilskin) -> u8 {
        o.size * 2
    }
    fn all<S: Stow>(s: &S) -> u8 {
        s.stow()
    }
    let sizes: Vec<Size> = vec![size, <Oilskin as Stow>::stow(&coat)];
    coat.stow()
        + n
        + m
        + a
        + b
        + PEGS
        + folded(&coat)
        + all(&coat)
        + hung["lamp"].holds
        + sizes.iter().sum::<Size>()
        + n as Size
}

struct Chit(u8);

fn main() {
    use fmt::Display;
    impl Display for Chit {
        fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
            write!(f, "chit {}", self.0)
        }
    }
    fn shown<D: Display>(d: D) -> String {
        format!("<{}>", d)
    }
    println!("{} {}", kit(), shown(Chit(4)));
    {
        use locker::count as tally;
        println!("{}", tally());
        {
            use locker::Knot::*;
            let k = Bowline;
            println!(
                "{}",
                match k {
                    Bowline => "bowline",
                    Reef => "reef",
                }
            );
        }
    }
}
