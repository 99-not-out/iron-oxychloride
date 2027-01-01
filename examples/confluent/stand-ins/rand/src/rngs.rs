use crate::{RngCore, SeedableRng};

/// A count that goes up by an odd number, and what is made of it by mixing its
/// bits: each number comes once before any comes again.
#[derive(Clone, Debug)]
pub struct StdRng {
    count: u64,
}

pub type ThreadRng = StdRng;

impl SeedableRng for StdRng {
    fn seed_from_u64(seed: u64) -> StdRng {
        StdRng { count: seed }
    }
}

impl RngCore for StdRng {
    fn next_u64(&mut self) -> u64 {
        self.count = self.count.wrapping_add(0x9e37_79b9_7f4a_7c15);
        let mut n = self.count;
        n = (n ^ n >> 30).wrapping_mul(0xbf58_476d_1ce4_e5b9);
        n = (n ^ n >> 27).wrapping_mul(0x94d0_49bb_1331_11eb);
        n ^ n >> 31
    }
}
