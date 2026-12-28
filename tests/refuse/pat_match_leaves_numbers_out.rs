// A `match` has to say what is done with every value of what it is given.
// Of numbers and characters rustc names what no arm takes as the ranges that
// are left over, from the lowest up: a number with its type after it, and the
// ends of a type by their names. It names up to three of them, and counts
// the rest. An arm with an `if` takes nothing, whatever its `if` says.
// Every function here is refused once; pat_match_leaves_numbers_out.expected
// says where, and with what words.

const BERTHS: u32 = 10;
const FROST: i32 = -5;
const NOON: u8 = 12;

fn tide(level: u8) -> &'static str {
    match level {
        0 => "slack",
        1 => "neap",
    }
}

fn sounding(fathoms: i32) -> &'static str {
    match fathoms {
        0 => "aground",
        1..=5 => "shoal",
        6.. => "deep",
    }
}

fn drift(knots: i8) -> &'static str {
    match knots {
        -1 => "astern",
        0 => "still",
    }
}

fn channel(marker: u16) -> u8 {
    match marker {
        0..=9 => 1,
        20..=29 => 2,
        40.. => 3,
    }
}

fn odd_bells(bells: u8) -> bool {
    match bells {
        1 => true,
        3 => true,
        5 => true,
        7 => true,
    }
}

fn last_ticket(number: u64) -> bool {
    match number {
        0..=18446744073709551614 => false,
    }
}

fn first_tickets(number: u64) -> bool {
    match number {
        1..=u64::MAX => false,
    }
}

fn crates_aboard(count: usize) -> &'static str {
    match count {
        0 => "empty",
        1 => "one",
    }
}

fn every_crate(count: usize) -> &'static str {
    match count {
        0..=usize::MAX => "some",
    }
}

fn two_holds(count: usize) -> &'static str {
    match count {
        0..=10 => "few",
        usize::MAX => "all",
    }
}

fn list(degrees: isize) -> &'static str {
    match degrees {
        0 => "upright",
        1.. => "to starboard",
    }
}

fn every_list(degrees: isize) -> &'static str {
    match degrees {
        isize::MIN..=isize::MAX => "listing",
    }
}

fn ledger(pence: u128) -> &'static str {
    match pence {
        0..=9 => "small change",
    }
}

fn balance(pence: i128) -> &'static str {
    match pence {
        0 => "square",
    }
}

fn flag(letter: char) -> u8 {
    match letter {
        'a'..='z' => 1,
    }
}

fn one_flag(letter: char) -> u8 {
    match letter {
        'q' => 1,
    }
}

fn lamp(lit: bool) -> &'static str {
    match lit {
        true => "lit",
    }
}

fn watch(hour: u8) -> &'static str {
    match hour {
        h if h < 4 => "middle",
        h if h < 8 => "morning",
    }
}

fn anchor(down: bool, strain: u32) -> &'static str {
    match down {
        true if strain > 3 => "dragging",
        false if strain > 3 => "adrift",
    }
}

fn hold(tonnes: u8) -> &'static str {
    match tonnes {
        0..10 => "light",
    }
}

fn signal(byte: u8) -> &'static str {
    match byte {
        b'a' => "able",
    }
}

fn quay(ships: u32) -> &'static str {
    match ships {
        BERTHS => "full",
        0 => "empty",
    }
}

fn thermometer(degrees: i32) -> &'static str {
    match degrees {
        FROST => "freezing hard",
        0.. => "above",
    }
}

fn dog_watch(hour: u8) -> &'static str {
    match hour {
        0..=NOON => "forenoon",
        20..=23 => "first",
    }
}

fn bearing(pair: (u8, u8)) -> u8 {
    match pair {
        (0, 0) => 1,
        (1, 1) => 2,
        (2..=255, _) => 3,
    }
}

fn borrowed(level: &u8) -> &'static str {
    match level {
        0 => "slack",
    }
}

fn mixed(pair: (bool, u8)) -> u8 {
    match pair {
        (true, 0) => 1,
        (false, _) => 2,
    }
}

fn main() {
    println!("{}", tide(0));
    println!("{}", sounding(3));
    println!("{}", drift(0));
    println!("{}", channel(5));
    println!("{}", odd_bells(1));
    println!("{}", last_ticket(4));
    println!("{}", first_tickets(4));
    println!("{}", crates_aboard(1));
    println!("{}", every_crate(1));
    println!("{}", two_holds(1));
    println!("{}", list(0));
    println!("{}", every_list(0));
    println!("{}", ledger(3));
    println!("{}", balance(0));
    println!("{}", flag('c'));
    println!("{}", one_flag('q'));
    println!("{}", lamp(true));
    println!("{}", watch(2));
    println!("{}", anchor(true, 9));
    println!("{}", hold(4));
    println!("{}", signal(b'a'));
    println!("{}", quay(10));
    println!("{}", thermometer(4));
    println!("{}", dog_watch(4));
    println!("{}", bearing((0, 0)));
    println!("{}", borrowed(&0));
    println!("{}", mixed((true, 0)));
}
