//! A crate beside the program: it is compiled each time, and what it needs is not.

use rope::{Line, Strength};

pub fn holds(line: &Line<u32>) -> String {
    format!(
        "{} strands hold {}",
        env!("STRANDS"),
        line.clone().strength()
    )
}
