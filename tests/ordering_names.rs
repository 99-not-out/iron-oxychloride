// The three answers of a comparison, brought in by their own names: as values and as
// patterns, one at a time, all at once, and under another name.

use std::cmp::Ordering::Equal;

mod scales {
    use std::cmp::Ordering::{self, Greater, Less};

    pub fn tip(left: u32, right: u32) -> Ordering {
        if left < right {
            Less
        } else if left > right {
            Greater
        } else {
            Ordering::Equal
        }
    }

    pub fn word(way: Ordering) -> &'static str {
        match way {
            Less => "rises",
            Greater => "sinks",
            super::Equal => "rests",
        }
    }
}

mod ledger {
    use core::cmp::Ordering::*;

    pub fn owing(paid: i64, due: i64) -> &'static str {
        match paid.cmp(&due) {
            Less => "short",
            Equal => "square",
            Greater => "over",
        }
    }

    pub fn all() -> [std::cmp::Ordering; 3] {
        [Greater, Equal, Less]
    }
}

mod renamed {
    use std::cmp::Ordering::Equal as Level;
    use std::cmp::Ordering as Way;

    pub fn level(a: f32, b: f32) -> bool {
        matches!(a.partial_cmp(&b), Some(Level))
    }

    pub fn back(way: Way) -> Way {
        way.reverse()
    }
}

fn by_weight(a: &(f64, &str), b: &(f64, &str)) -> std::cmp::Ordering {
    a.0.partial_cmp(&b.0).unwrap_or(Equal)
}

fn main() {
    println!("{:?} {:?} {:?}", scales::tip(1, 2), scales::tip(2, 1), scales::tip(2, 2));
    println!("{} {} {}", scales::word(scales::tip(1, 2)), scales::word(scales::tip(9, 2)), scales::word(Equal));
    println!("{} {} {}", ledger::owing(5, 9), ledger::owing(9, 9), ledger::owing(10, 9));
    println!("{:?}", ledger::all());
    println!("{} {}", renamed::level(1.5, 1.5), renamed::level(1.5, f32::NAN));
    println!("{:?}", renamed::back(Equal.then(std::cmp::Ordering::Less)));

    let mut sacks = vec![(2.5, "oats"), (1.0, "chaff"), (0.5, "seed"), (2.5, "bran")];
    sacks.sort_by(|a, b| a.0.partial_cmp(&b.0).unwrap_or(Equal));
    println!("{:?}", sacks.iter().map(|s| s.1).collect::<Vec<_>>());
    sacks.sort_by(by_weight);
    println!("{}", sacks.len());
    let ties = sacks.iter().filter(|s| by_weight(s, &(2.5, "")) == Equal).count();
    println!("{} {:?}", ties, by_weight(&(f64::NAN, "husks"), &(2.5, "")));
    let first = match 3.cmp(&3) {
        Equal => "the same",
        _ => "not the same",
    };
    println!("{}", first);
    if let Equal = "a".cmp("a") {
        println!("alike");
    }
    println!("{}", Equal == std::cmp::Ordering::Equal && Equal != std::cmp::Ordering::Greater);
    println!("{:?} {:?}", Equal.is_eq(), Equal as i32);
}
