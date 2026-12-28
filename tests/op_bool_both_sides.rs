// `&`, `|` and `^` on bools are not `&&` and `||`: both sides are worked
// out, the left one first, whatever the left one turned out to be.

use std::cell::RefCell;
use std::ops::{BitAnd, BitOr, BitXor};

fn knock(seen: &RefCell<Vec<u32>>, door: u32, answer: bool) -> bool {
    seen.borrow_mut().push(door);
    answer
}

fn show(what: &str, answer: bool, seen: &RefCell<Vec<u32>>) {
    println!("{:<12} {:<5} knocked at {:?}", what, answer, seen.borrow());
    seen.borrow_mut().clear();
}

struct Sluice {
    name: &'static str,
    level: u32,
    turns: u32,
}

impl Sluice {
    // lets water through, and says whether anything changed
    fn settle(&mut self, floor: u32) -> bool {
        self.turns += 1;
        if self.level > floor {
            self.level -= 1;
            true
        } else {
            false
        }
    }
}

fn count_up(calls: &mut u32, answer: bool) -> bool {
    *calls += 1;
    answer
}

fn main() {
    let seen = RefCell::new(Vec::new());

    // the eager operators
    let both = knock(&seen, 1, false) & knock(&seen, 2, true);
    show("false & _", both, &seen);
    let both = knock(&seen, 1, true) & knock(&seen, 2, false);
    show("true & _", both, &seen);
    let either = knock(&seen, 3, true) | knock(&seen, 4, false);
    show("true | _", either, &seen);
    let either = knock(&seen, 3, false) | knock(&seen, 4, false);
    show("false | _", either, &seen);
    let one = knock(&seen, 5, true) ^ knock(&seen, 6, true);
    show("true ^ _", one, &seen);

    // the lazy ones, to set beside them
    let both = knock(&seen, 1, false) && knock(&seen, 2, true);
    show("false && _", both, &seen);
    let either = knock(&seen, 3, true) || knock(&seen, 4, false);
    show("true || _", either, &seen);

    // a literal on one side does not save the other from being called
    let both = false & knock(&seen, 7, true);
    show("lit & _", both, &seen);
    let either = knock(&seen, 8, false) | true;
    show("_ | lit", either, &seen);

    // chains, and the two kinds mixed
    let all = knock(&seen, 1, false) & knock(&seen, 2, false) & knock(&seen, 3, true);
    show("three &", all, &seen);
    let any = knock(&seen, 1, true) | knock(&seen, 2, true) | knock(&seen, 3, false);
    show("three |", any, &seen);
    let mixed = knock(&seen, 1, false) & knock(&seen, 2, true) | knock(&seen, 3, true);
    show("& then |", mixed, &seen);
    let mixed = knock(&seen, 1, false) && (knock(&seen, 2, true) | knock(&seen, 3, true));
    show("&& of |", mixed, &seen);
    let mixed = (knock(&seen, 1, true) | knock(&seen, 2, true)) && knock(&seen, 3, false);
    show("| then &&", mixed, &seen);

    // as the condition of an `if` and of a `while`
    if knock(&seen, 9, true) | knock(&seen, 10, true) {
        show("if |", true, &seen);
    }
    let mut left = 3;
    while (left > 0) & knock(&seen, left, left > 1) {
        left -= 1;
    }
    show("while &", left == 1, &seen);

    // by the names their traits give them, and through references
    let named = knock(&seen, 11, false).bitand(knock(&seen, 12, true));
    show("bitand", named, &seen);
    let named = BitOr::bitor(knock(&seen, 13, true), knock(&seen, 14, true));
    show("bitor", named, &seen);
    let named = BitXor::bitxor(knock(&seen, 15, false), knock(&seen, 16, true));
    show("bitxor", named, &seen);
    let (yes, no) = (&true, &false);
    println!("{} {} {} {}", yes & no, yes | no, yes ^ no, *yes & knock(&seen, 17, true));
    show("refs", true, &seen);

    // the compound ones
    let mut held = false;
    held &= knock(&seen, 18, true);
    held |= knock(&seen, 19, true);
    held |= knock(&seen, 20, false);
    held ^= knock(&seen, 21, true);
    show("compound", held, &seen);

    // every sluice is to be turned each round, not only up to the first that moved
    let mut sluices = [
        Sluice { name: "upper", level: 4, turns: 0 },
        Sluice { name: "middle", level: 2, turns: 0 },
        Sluice { name: "lower", level: 3, turns: 0 },
    ];
    let mut rounds = 0;
    loop {
        let mut moved = false;
        for sluice in sluices.iter_mut() {
            moved = moved | sluice.settle(1);
        }
        rounds += 1;
        if !moved {
            break;
        }
    }
    for sluice in &sluices {
        println!("{}: level {} after {} turns", sluice.name, sluice.level, sluice.turns);
    }
    println!("{} rounds", rounds);

    // and a fold of them calls the function for every item
    let mut calls = 0;
    let mut clear = true;
    for depth in [3, 0, 5, 0, 2] {
        clear = clear & count_up(&mut calls, depth > 0);
    }
    println!("clear: {} after {} calls", clear, calls);
    let mut calls = 0;
    let any_deep = [1, 9, 2, 8].iter().fold(false, |found, &d| found | count_up(&mut calls, d > 5));
    println!("deep: {} after {} calls", any_deep, calls);
}
