//! Wood: what the other crate builds with.

use std::fmt;

pub mod timber;

pub use timber::Timber;

/// How many planks were sawn, by whoever saws them.
pub static SAWN: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);

pub const LONGEST: u32 = 12;

#[derive(Debug, Clone, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub struct Plank {
    pub of: Timber,
    length: u32,
}

impl Plank {
    pub fn sawn(of: Timber, length: u32) -> Result<Plank, TooLong> {
        if length > LONGEST {
            return Err(TooLong { length });
        }
        SAWN.fetch_add(1, std::sync::atomic::Ordering::SeqCst);
        Ok(Plank { of, length })
    }

    pub fn length(&self) -> u32 {
        self.length
    }

    pub(crate) fn weight(&self) -> u32 {
        self.length * self.of.density()
    }
}

#[derive(Debug, PartialEq)]
pub struct TooLong {
    length: u32,
}

impl fmt::Display for TooLong {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "a plank of {} is longer than {}", self.length, LONGEST)
    }
}

impl std::error::Error for TooLong {}

/// What has a weight. Programs implement it for things of their own.
pub trait Weighs {
    const UNIT: &'static str = "kg";

    fn weighs(&self) -> u32;

    fn label(&self) -> String {
        format!("{} {}", self.weighs(), Self::UNIT)
    }
}

impl Weighs for Plank {
    fn weighs(&self) -> u32 {
        self.weight()
    }
}

impl<T: Weighs> Weighs for Vec<T> {
    fn weighs(&self) -> u32 {
        self.iter().map(|x| x.weighs()).sum()
    }
}

impl Weighs for u32 {
    const UNIT: &'static str = "each";

    fn weighs(&self) -> u32 {
        *self
    }
}

pub fn heaviest<'a, T: Weighs>(of: &'a [T]) -> Option<&'a T> {
    of.iter().max_by_key(|x| x.weighs())
}

/// Says a thing and what it weighs, by a function of this crate's.
#[macro_export]
macro_rules! weigh {
    ($thing:expr) => {
        $crate::report(stringify!($thing), &$thing)
    };
}

/// What the macros of this crate write calls of, wherever they are called.
#[doc(hidden)]
pub mod inside {
    pub use core::{concat, stringify};
}

/// A name with a mark before it, by the library's macros as this crate has them.
#[macro_export]
macro_rules! tagged {
    ($name:ident) => {
        $crate::inside::concat!("#", $crate::inside::stringify!($name))
    };
}

// (nobody else's: a macro has its name, and is for all)
mod knot;

#[macro_export]
macro_rules! knot {
    ($turns:expr) => {
        $crate::tied($turns)
    };
}

pub fn tied(turns: usize) -> String {
    knot::drawn(turns)
}

pub fn report(name: &str, thing: &dyn Labelled) -> String {
    format!("{name}: {}", thing.said())
}

pub trait Labelled {
    fn said(&self) -> String;
}

impl<T: Weighs> Labelled for T {
    fn said(&self) -> String {
        self.label()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn planks_are_not_too_long() {
        assert_eq!(Plank::sawn(Timber::Oak, 13), Err(TooLong { length: 13 }));
        assert_eq!(hull::Mast::default().height, 0.0);
    }
}
