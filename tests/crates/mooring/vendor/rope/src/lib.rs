//! Lines of several strands.

use std::ops::Add;

const fn number(text: &str) -> u32 {
    let mut n = 0;
    let mut i = 0;
    while i < text.len() {
        n = n * 10 + (text.as_bytes()[i] - b'0') as u32;
        i += 1;
    }
    n
}

pub const MADE_FOR: u32 = number(env!("MADE_FOR")) * if cfg!(feature = "wide") { 2 } else { 1 };

pub const MAKER: Option<&str> = option_env!("ROPE_MAKER");

pub trait Strength {
    fn strength(&self) -> u32;
}

#[derive(Debug, Clone)]
pub struct Line<T> {
    strands: Vec<T>,
}

impl<T: Copy + Ord + Add<Output = T>> Line<T> {
    pub fn new(strands: Vec<T>) -> Self {
        Line { strands }
    }

    pub fn longest(&self) -> Option<T> {
        self.strands.iter().copied().max()
    }
}

impl<T: Copy + Into<u32>> Strength for Line<T> {
    fn strength(&self) -> u32 {
        self.strands
            .iter()
            .map(|&strand| strand.into() * MADE_FOR)
            .sum()
    }
}
