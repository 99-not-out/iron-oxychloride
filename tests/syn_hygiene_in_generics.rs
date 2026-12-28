// A macro's names are its own in generic code too. A generic function, the
// methods of a generic impl and a trait's default method are each compiled
// from a copy of what was read, once for each set of types: and the copy has
// to know which names a macro wrote, as what was read knows it.

use std::fmt::Display;

// `ballast` here is the macro's, whatever its caller calls its own.
macro_rules! with_ballast {
    ($load:expr) => {{
        let ballast = 100;
        $load + ballast
    }};
}

fn plain_draught(load: i32) -> i32 {
    let ballast = load;
    with_ballast!(ballast)
}

fn draught<T: Into<i32>>(load: T) -> i32 {
    let ballast = load.into();
    with_ballast!(ballast)
}

trait Berth {
    fn length(&self) -> i32;

    // a default method, which is copied for each type that takes it
    fn room(&self) -> i32 {
        let ballast = self.length();
        with_ballast!(ballast)
    }
}

struct Quay(i32);

impl Berth for Quay {
    fn length(&self) -> i32 {
        self.0
    }
}

struct Hold<T> {
    cargo: Vec<T>,
}

impl<T: Clone> Hold<T> {
    fn weight(&self) -> usize {
        let ballast = self.cargo.len();
        with_ballast!(ballast)
    }
}

// The macro's `held` is not the caller's, which alone may be assigned to.
macro_rules! change_over {
    ($left:ident, $right:ident) => {
        let held = $left;
        $left = $right;
        $right = held;
    };
}

fn crossed<T: Copy>(port: T, starboard: T) -> (T, T) {
    let mut held = port;
    let mut other = starboard;
    change_over!(held, other);
    (held, other)
}

// A macro that is defined among the statements of a generic function names
// what was there when it was defined.
fn soundings<T: Copy + Into<i32>>(depth: T) -> i32 {
    let datum = 10;
    macro_rules! above_datum {
        ($reading:expr) => {
            $reading + datum
        };
    }
    let datum = 1000;
    above_datum!(depth.into()) + datum
}

// A label is a name: the macro's `'watch` and the caller's are two loops.
macro_rules! one_watch {
    ($work:block) => {
        'watch: loop {
            $work
            break 'watch;
        }
    };
}

fn watches<T: Copy>(flag: T) -> (u32, T) {
    let mut bells = 0;
    'watch: for _ in 0..3 {
        one_watch!({
            bells += 1;
            if bells == 2 {
                break 'watch;
            }
        });
    }
    (bells, flag)
}

// So is what the braces of a format string name.
macro_rules! chalked {
    ($theirs:expr) => {{
        let mark = "the macro's mark";
        format!("{mark} / {}", $theirs)
    }};
}

fn slate<T: Display>(tally: T) -> String {
    let mark = "the caller's mark";
    chalked!(format!("{mark}: {tally}"))
}

// A macro may write a whole impl with type parameters, `self` and all: an
// inherent one, one of a trait, and a trait with a default method.
trait Tonnage {
    fn tons(&self) -> u32;
}

impl Tonnage for u8 {
    fn tons(&self) -> u32 {
        *self as u32
    }
}

macro_rules! tonnage_of_pairs {
    ($first:ident, $second:ident) => {
        impl<$first: Tonnage, $second: Tonnage> Tonnage for ($first, $second) {
            fn tons(&self) -> u32 {
                self.0.tons() + self.1.tons()
            }
        }
    };
}

tonnage_of_pairs!(Fore, Aft);

struct Lighter<T>(T);

macro_rules! tonnage_of_lighters {
    ($inside:ident) => {
        impl<$inside: Tonnage> Tonnage for Lighter<$inside> {
            fn tons(&self) -> u32 {
                self.0.tons() + 1
            }
        }
        impl<$inside: Copy> Lighter<$inside> {
            fn unload(&self) -> $inside {
                self.0
            }
        }
    };
}

tonnage_of_lighters!(Cargo);

macro_rules! twice_over {
    () => {
        trait Doubled {
            fn once(&self) -> u32;
            fn twice(&self) -> u32 {
                self.once() * 2
            }
        }
    };
}

twice_over!();

impl Doubled for u8 {
    fn once(&self) -> u32 {
        *self as u32
    }
}

fn main() {
    println!(
        "{} {} {} {}",
        plain_draught(5),
        draught(5u8),
        Quay(5).room(),
        Hold { cargo: vec!['a', 'b', 'c', 'd', 'e'] }.weight()
    );
    println!("{:?} {:?}", crossed(1, 2), crossed("port", "starboard"));
    println!("{} {}", soundings(1u8), soundings(2i16));
    println!("{:?} {:?}", watches('x'), watches(0.5));
    println!("{}", slate(12));
    println!("{}", slate("a dozen"));
    println!("{} {}", (3u8, 4u8).tons(), Lighter((1u8, 2u8)).tons());
    println!("{} {}", Lighter(9u8).unload(), 21u8.twice());
}
