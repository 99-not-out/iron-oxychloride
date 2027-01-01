use ladle::Pour;
use mould::{noted, weighed, Maker};

mod melt;

mod hand {
    pub use ladle::Pour;
}

/// A bar, which is documented.
#[derive(Debug, Clone, Pour, PartialEq)]
pub struct Bar {
    pub(crate) metal: String,
    #[pour(name = "mass")]
    weight: u32,
    /// Nobody asks for this.
    #[pour(skip)]
    #[allow(dead_code)]
    stamp: Option<Vec<(u8, u8)>>,
    #[cfg(any())]
    never: Missing<u8, u8>,
}

#[derive(Pour)]
struct Pair<'a, T: Clone, U>(&'a T, U)
where
    T: 'a;

#[derive(Pour)]
enum Step {
    Cold,
    Warm(u32),
    Hot {
        r#type: String,
        #[cfg_attr(all(), pour(name = "degrees"))]
        by: u32,
    },
    #[cfg(any())]
    Gone(Missing),
}

#[derive(Maker, Debug)]
struct Order {
    what: String,
    how_many: u32,
}

#[weighed]
#[derive(Debug, Default)]
struct Ingot {
    metal: &'static str,
}

#[derive(Debug, Clone)]
#[mould::kept(as = "it is")]
struct Slab {
    thick: u8,
}

#[noted]
fn double(x: u32) -> u32 {
    x * 2
}

struct Hearth;

impl Hearth {
    #[noted("the bellows")]
    #[allow(dead_code)]
    fn blow(&self, times: u32) -> u32 {
        double(times) + 1
    }
}

trait Glow {
    #[noted("by default")]
    fn glow(&self) -> char {
        '*'
    }
}

impl Glow for Hearth {}

mould::ores! { Iron = 7, Tin = 3 }

macro_rules! casting {
    ($name:ident, $ty:ty, $($value:expr),*) => {
        #[derive(ladle::Pour)]
        struct $name {
            inside: Vec<$ty>,
        }
        impl $name {
            fn all() -> u32 {
                mould::total!($($value),*) * 10
            }
        }
    };
}

casting!(Cast, u32, 1 + 1, 2 * 3);

fn size(n: u32) -> &'static str {
    match n {
        mould::any_of!(1, 2, 3) => "small",
        mould::any_of!(10..=20) => "large",
        _ => "odd",
    }
}

fn offset(by: i32) -> i32 {
    by * 100
}

fn main() {
    let bar = Bar {
        metal: "tin".into(),
        weight: 4,
        stamp: None,
    };
    println!("{} {}", bar.pour(), Bar::KIND);
    println!("{}", Pair(&bar.clone(), vec![1, 2]).pour());
    let hot = Step::Hot {
        r#type: "white".to_string(),
        by: 900,
    };
    for step in [Step::Cold, Step::Warm(40), hot] {
        println!("{}", step.pour());
    }
    println!(
        "{:?}",
        OrderMaker::default().how_many(3).what("bell".into()).make()
    );
    println!(
        "{:?} {:?}",
        Ingot {
            metal: "zinc",
            weight: 2
        },
        Ingot::default()
    );
    println!("{:?}", Slab { thick: 1 }.clone());
    println!("{} {}", Hearth.blow(4), Hearth.glow());
    println!("{} {} {:?}", Iron::WEIGHT, Tin::WEIGHT, ORES);
    println!("{} {}", Cast { inside: vec![5] }.pour(), Cast::all());
    println!("{} {} {}", size(2), size(15), size(7));
    let row: mould::row_of!(u8) = [7; 3];
    mould::let_both!(one, both = 20 + 1);
    println!("{row:?} {one} {both} {}", mould::total!());
    let n = 20;
    println!("{} {n}", mould::twice!(n + 1));
    println!("{:?}", mould::package!());

    #[derive(Pour)]
    struct Inner {
        deep: u32,
    }
    println!("{} {}", Inner { deep: 1 }.pour(), melt::melted());
}
