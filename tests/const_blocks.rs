//! `const { .. }`: a block that is worked out as a constant is, wherever an
//! expression may stand.

use std::cell::Cell;

const fn squared(n: usize) -> usize {
    n * n
}

struct Tray<T, const N: usize> {
    slots: [Option<T>; N],
}

impl<T, const N: usize> Tray<T, N> {
    fn new() -> Self {
        const { assert!(N > 0, "a tray of nothing") };
        // (an Option<T> is copied only if a T is: a constant is made again)
        Tray {
            slots: [const { None }; N],
        }
    }

    fn room() -> usize {
        const { squared(N) + 1 }
    }
}

fn weekdays() -> &'static [&'static str] {
    const { &["mon", "tue", "wed"] }
}

fn main() {
    let mut tray = Tray::<String, 3>::new();
    tray.slots[1] = Some("cup".to_string());
    println!("{:?} {}", tray.slots, Tray::<u8, 5>::room());

    let counters = [const { Cell::new(0) }; 3];
    counters[2].set(9);
    println!("{:?}", counters.each_ref().map(|counter| counter.get()));

    let kind = 2;
    let named = match kind {
        2 => {
            const {
                let half = 8;
                half + half
            }
        }
        _ => 0,
    };
    println!("{named}");

    // one that begins a statement ends it, as any block does
    const {}
    const { squared(3) };
    println!("{}", const { squared(3) }.pow(2));
    println!("{:?}", weekdays());
}
