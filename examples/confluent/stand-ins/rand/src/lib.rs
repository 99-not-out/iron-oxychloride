//! A stand-in for the crate `rand`: numbers that nobody could have told, for
//! shuffling and for waiting a little more or less. They are not for secrets.

use std::fs::File;
use std::io::Read;
use std::sync::{LazyLock, Mutex, PoisonError};

mod range;
pub mod rngs;
pub mod seq;

pub use range::SampleRange;

/// What draws numbers.
pub trait RngCore {
    fn next_u64(&mut self) -> u64;

    fn next_u32(&mut self) -> u32 {
        (self.next_u64() >> 32) as u32
    }
}

impl<R: RngCore + ?Sized> RngCore for &mut R {
    fn next_u64(&mut self) -> u64 {
        (**self).next_u64()
    }
}

/// What can be drawn of a type with nothing said about it.
pub trait Drawn: Sized {
    fn drawn<R: RngCore + ?Sized>(rng: &mut R) -> Self;
}

macro_rules! integers_are_drawn {
    ($($t:ty)*) => {
        $(impl Drawn for $t {
            fn drawn<R: RngCore + ?Sized>(rng: &mut R) -> $t {
                rng.next_u64() as $t
            }
        })*
    };
}
integers_are_drawn!(u8 u16 u32 u64 usize i8 i16 i32 i64 isize);

impl Drawn for f64 {
    /// From 0 up to 1, which it never is.
    fn drawn<R: RngCore + ?Sized>(rng: &mut R) -> f64 {
        (rng.next_u64() >> 11) as f64 / (1u64 << 53) as f64
    }
}

impl Drawn for bool {
    fn drawn<R: RngCore + ?Sized>(rng: &mut R) -> bool {
        rng.next_u64() >> 63 == 1
    }
}

pub trait Rng: RngCore {
    fn random<T: Drawn>(&mut self) -> T {
        T::drawn(self)
    }

    fn random_range<T, S: SampleRange<T>>(&mut self, range: S) -> T {
        range.sample(self)
    }

    fn random_bool(&mut self, p: f64) -> bool {
        self.random::<f64>() < p
    }
}

impl<R: RngCore + ?Sized> Rng for R {}

pub trait SeedableRng: Sized {
    fn seed_from_u64(seed: u64) -> Self;

    /// One that begins where no other does.
    fn from_os_rng() -> Self {
        let mut seed = [0; 8];
        File::open("/dev/urandom")
            .and_then(|mut file| file.read_exact(&mut seed))
            .expect("the system gives no random numbers");
        Self::seed_from_u64(u64::from_ne_bytes(seed))
    }
}

/// What begins each that `rng` gives: the system is asked once.
static SEEDS: LazyLock<Mutex<rngs::StdRng>> = LazyLock::new(|| Mutex::new(rngs::StdRng::from_os_rng()));

/// The one to draw from where it does not matter which it is.
pub fn rng() -> rngs::ThreadRng {
    let seed = SEEDS.lock().unwrap_or_else(PoisonError::into_inner).next_u64();
    rngs::ThreadRng::seed_from_u64(seed)
}

pub fn random<T: Drawn>() -> T {
    rng().random()
}
