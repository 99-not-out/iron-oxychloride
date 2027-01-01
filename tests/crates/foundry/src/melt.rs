//! A module where the derive comes by a `use` that is further down.

#[derive(Pour)]
pub struct Melt(pub u32);

pub fn melted() -> String {
    Melt(3).pour()
}

use crate::hand::Pour;
