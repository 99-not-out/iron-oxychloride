use crate::Rng;

/// Of a row of things in an order.
pub trait SliceRandom {
    /// Puts them in another, any of them as likely as the next.
    fn shuffle<R: Rng + ?Sized>(&mut self, rng: &mut R);
}

impl<T> SliceRandom for [T] {
    fn shuffle<R: Rng + ?Sized>(&mut self, rng: &mut R) {
        for last in (1..self.len()).rev() {
            self.swap(last, rng.random_range(0..=last));
        }
    }
}
