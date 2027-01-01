use crate::{Drawn, RngCore};
use std::ops::{Range, RangeInclusive};

/// A range that one value of the type `T` can be drawn from.
pub trait SampleRange<T> {
    fn sample<R: RngCore + ?Sized>(self, rng: &mut R) -> T;
}

/// A number below BOUND, or any where BOUND is 0: each as likely as the next.
fn below<R: RngCore + ?Sized>(rng: &mut R, bound: u64) -> u64 {
    if bound == 0 {
        return rng.next_u64();
    }
    // (the last numbers, which do not make up a whole turn, are drawn again)
    let over = u64::MAX - u64::MAX % bound;
    loop {
        let drawn = rng.next_u64();
        if drawn < over {
            return drawn % bound;
        }
    }
}

/// A type of which there are ranges that a value can be drawn from.
pub trait Uniform: Copy + PartialOrd {
    /// One from START up to END, which it may be if that is INCLUDED.
    fn between<R: RngCore + ?Sized>(start: Self, end: Self, included: bool, rng: &mut R) -> Self;
}

macro_rules! integers_are_uniform {
    ($($t:ty)*) => {
        $(impl Uniform for $t {
            fn between<R: RngCore + ?Sized>(start: $t, end: $t, included: bool, rng: &mut R) -> $t {
                // (0 is what all the numbers of 64 bits come to)
                let width = (end as i128 - start as i128 + i128::from(included)) as u64;
                (start as i128 + below(rng, width) as i128) as $t
            }
        })*
    };
}
integers_are_uniform!(u8 u16 u32 u64 usize i8 i16 i32 i64 isize);

impl Uniform for f64 {
    fn between<R: RngCore + ?Sized>(start: f64, end: f64, _included: bool, rng: &mut R) -> f64 {
        start + (end - start) * f64::drawn(rng)
    }
}

impl<T: Uniform> SampleRange<T> for Range<T> {
    fn sample<R: RngCore + ?Sized>(self, rng: &mut R) -> T {
        assert!(self.start < self.end, "cannot sample empty range");
        T::between(self.start, self.end, false, rng)
    }
}

impl<T: Uniform> SampleRange<T> for RangeInclusive<T> {
    fn sample<R: RngCore + ?Sized>(self, rng: &mut R) -> T {
        let (start, end) = self.into_inner();
        assert!(start <= end, "cannot sample empty range");
        T::between(start, end, true, rng)
    }
}
