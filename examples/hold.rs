// hold.rs -- a program with arguments, a panic and tests: the one that
// docs/compiler-guide.md runs, tests and builds.
//
//   bin/clrust examples/hold.rs            61 tons aboard, of 100 allowed
//   bin/clrust examples/hold.rs 50         the same of 50, then a panic: status 101
//   bin/clrust test examples/hold.rs       its two tests, as `cargo test` reports them
//   bin/clrust build examples/hold.rs -o hold
//
// It is plain Rust: `rustc hold.rs` builds it, and `rustc --test hold.rs` its tests.

use std::env;

#[derive(Debug)]
enum Lot {
    Grain { sacks: u32 },
    Timber { lengths: u32, feet: u32 },
    Ballast,
}

impl Lot {
    fn tons(&self) -> u32 {
        match self {
            Lot::Grain { sacks } => sacks / 16,
            Lot::Timber { lengths, feet } => lengths * feet / 45,
            Lot::Ballast => 12,
        }
    }
}

fn laden(hold: &[Lot]) -> u32 {
    hold.iter().map(Lot::tons).sum()
}

fn main() {
    let hold = [Lot::Grain { sacks: 400 }, Lot::Timber { lengths: 60, feet: 18 }, Lot::Ballast];
    let limit: u32 = match env::args().nth(1) {
        Some(word) => word.parse().expect("the limit is a number of tons"),
        None => 100,
    };
    let tons = laden(&hold);
    println!("{tons} tons aboard, of {limit} allowed");
    if tons > limit {
        panic!("overladen by {} tons", tons - limit);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ballast_alone_is_twelve_tons() {
        assert_eq!(laden(&[Lot::Ballast]), 12);
    }

    #[test]
    fn an_empty_hold_carries_nothing() {
        assert_eq!(laden(&[]), 0);
    }
}
