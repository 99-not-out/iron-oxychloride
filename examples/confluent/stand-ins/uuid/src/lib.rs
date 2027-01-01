//! A stand-in for the crate `uuid`: what is drawn by lot, a version 4.

use std::fs::File;
use std::io::Read;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct Uuid(u128);

impl Uuid {
    pub fn new_v4() -> Uuid {
        let mut drawn = [0; 16];
        File::open("/dev/urandom")
            .and_then(|mut file| file.read_exact(&mut drawn))
            .expect("the system gives no random numbers");
        Uuid(u128::from_ne_bytes(drawn) & !(0xf << 76) & !(0x3 << 62) | 0x4 << 76 | 0x2 << 62)
    }

    pub fn as_u64_pair(&self) -> (u64, u64) {
        ((self.0 >> 64) as u64, self.0 as u64)
    }
}
