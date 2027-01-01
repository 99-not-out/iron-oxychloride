//! What a `#[cfg]` leaves out is that item, and not the one after it: whatever
//! stands before the braces. And a width that a macro was given, in a `#[cfg]`.

use std::fmt::Debug;

trait Gauge {
    fn reading(&self) -> String;
}

#[cfg(feature = "nightly")]
#[cfg_attr(docsrs, doc(cfg(feature = "nightly")))]
impl Gauge for ! {
    fn reading(&self) -> String {
        *self
    }
}

struct Barometer;

impl Gauge for Barometer {
    fn reading(&self) -> String {
        "1013".to_string()
    }
}

#[cfg(feature = "nightly")]
fn stuck<F>(_: F) -> !
where
    F: for<'a> Fn(&'a u8) -> !,
{
    loop {}
}

macro_rules! gauges {
    ($($ty:ident $unit:expr)*) => {
        $(
            impl Gauge for $ty {
                fn reading(&self) -> String {
                    format!("{}{}", self, $unit)
                }
            }
        )*
    };
}

gauges! { u8 "mm" i32 "C" }

#[cfg(any())]
impl<T> Gauge for fn(T) -> ! {
    fn reading(&self) -> String {
        if let Some(x) = match 1 {
            _ => Some(2),
        } {
            format!("{x}")
        } else {
            String::new()
        }
    }
}

struct Pair<A, B>(A, B);

#[cfg(not(all()))]
impl<A, B> Gauge for &Pair<A, B> {
    fn reading(&self) -> String {
        unreachable!()
    }
}

impl<A: Gauge, B: Gauge> Gauge for Pair<A, B> {
    fn reading(&self) -> String {
        format!("{} and {}", self.0.reading(), self.1.reading())
    }
}

/// One function for each width that there is an atomic of.
macro_rules! widths {
    ($($name:ident $size:expr)*) => {
        $(
            #[cfg(target_has_atomic = $size)]
            fn $name() -> Option<&'static str> {
                Some($size)
            }

            #[cfg(not(target_has_atomic = $size))]
            fn $name() -> Option<&'static str> {
                None
            }
        )*
    };
}

widths! { narrow "8" wide "64" vast "4096" }

fn show(x: impl Debug) {
    println!("{x:?}");
}

fn main() {
    println!("{}", Barometer.reading());
    println!("{}", Pair(7u8, Pair(-3, Barometer)).reading());
    show((narrow(), wide(), vast()));

    let mut n = 3;
    #[cfg(any())]
    for _ in 0.. {
        n
    }
    {
        n += 100;
    }
    #[cfg(any())]
    while !{ n > 5 } {
        n += 100;
    }
    n += 1;
    #[cfg(any())]
    'outer: for x in !0..0 {
        n += x;
    }
    println!("{n}");
}
