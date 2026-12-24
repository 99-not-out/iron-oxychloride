// What can be a key: anything that can be hashed and compared, and two keys
// are one when `==` says so. Structs and enums come by both with #[derive].

use std::collections::{HashMap, HashSet};
use std::hash::Hash;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord)]
enum Suit {
    Cups,
    Coins,
    Swords,
}

#[derive(Debug, Clone, PartialEq, Eq, Hash)]
enum Move {
    Pass,
    Play(Suit, u8),
    Swap { from: usize, to: usize },
    Say(String),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
struct Square {
    file: char,
    rank: u8,
}

#[derive(Debug, Clone, PartialEq, Eq, Hash)]
struct Seat {
    table: u16,
    guest: String,
    wants: Vec<Suit>,
}

// How many different things there are in a list, whatever they are.
fn distinct<T: Hash + Eq + Clone>(items: &[T]) -> usize {
    let seen: HashSet<T> = items.iter().cloned().collect();
    seen.len()
}

// The first thing in a list that has been met before.
fn first_repeat<T: Hash + Eq>(items: Vec<T>) -> Option<T> {
    let mut seen = HashSet::new();
    for item in items {
        if seen.contains(&item) {
            return Some(item);
        }
        seen.insert(item);
    }
    None
}

fn main() {
    // numbers of every size, and what stands for a number
    let mut by_number: HashMap<i64, &str> = HashMap::new();
    by_number.insert(-1, "minus one");
    by_number.insert(0, "nought");
    by_number.insert(i64::MAX, "the most");
    by_number.insert(i64::MIN, "the least");
    println!("{:?} {:?} {:?}", by_number.get(&-1), by_number.get(&i64::MIN), by_number.get(&1));
    let wide: HashSet<u128> = HashSet::from([u128::MAX, 1 << 100, 7]);
    println!("{} {} {}", wide.contains(&(1 << 100)), wide.contains(&u128::MAX), wide.contains(&(1 << 99)));
    let flags: HashMap<bool, char> = HashMap::from([(true, 'y'), (false, 'n')]);
    println!("{} {}", flags[&true], flags[&(1 > 2)]);
    let nothing: HashMap<(), u8> = HashMap::from([((), 1), ((), 2)]);
    println!("{:?}", nothing);

    // text, owned and borrowed, and bytes
    let mut owners: HashMap<String, usize> = HashMap::new();
    for word in ["Tern", "tern", "TERN", "tern"] {
        let n = owners.len();
        owners.entry(word.to_string()).or_insert(n);
    }
    println!("{} {:?} {:?}", owners.len(), owners.get("TERN"), owners.get("tERN"));
    let key = String::from("te") + "rn";
    println!("{:?} {:?}", owners.get(&key), owners.get(key.as_str()));
    let mut signals: HashMap<Vec<u8>, &str> = HashMap::new();
    signals.insert(vec![1, 0, 1], "stand by");
    signals.insert(b"SOS".to_vec(), "distress");
    signals.insert(Vec::new(), "silence");
    let asked = [1u8, 0, 1];
    println!("{:?} {:?}", signals.get(&asked[..]), signals.get(&vec![83, 79, 83]));
    println!("{:?} {:?}", signals.get(&asked[..2]), signals.get(&asked[..0]));

    // tuples and options: every part counts
    let mut grid: HashMap<(i32, i32), char> = HashMap::new();
    let mut at = (0, 0);
    for mark in "abc".chars() {
        grid.insert(at, mark);
        at.0 += 1;
        at.1 -= 2;
    }
    println!("{:?} {:?} {:?}", grid.get(&(0, 0)), grid.get(&(2, -4)), grid.get(&(-4, 2)));
    println!("{:?} {}", at, grid.len());
    let mut maybe: HashMap<Option<u8>, u32> = HashMap::new();
    for held in [Some(3), None, Some(3), Some(0), None, None] {
        *maybe.entry(held).or_insert(0) += 1;
    }
    println!("{:?} {:?} {:?} {:?}", maybe[&None], maybe[&Some(3)], maybe[&Some(0)], maybe.get(&Some(1)));

    // enums: the variant, and whatever it carries
    let mut tricks: HashMap<Suit, Vec<u8>> = HashMap::new();
    for (suit, card) in [(Suit::Coins, 7), (Suit::Cups, 2), (Suit::Coins, 1)] {
        tricks.entry(suit).or_default().push(card);
    }
    let mut suits: Vec<_> = tricks.iter().collect();
    suits.sort();
    println!("{:?} {}", suits, tricks.contains_key(&Suit::Swords));
    let mut played: HashMap<Move, u32> = HashMap::new();
    let moves = [
        Move::Play(Suit::Cups, 2),
        Move::Pass,
        Move::Swap { from: 1, to: 2 },
        Move::Say(String::from("knock")),
        Move::Play(Suit::Cups, 2),
        Move::Swap { from: 2, to: 1 },
        Move::Pass,
        Move::Say("knock".to_string()),
        Move::Play(Suit::Cups, 3),
        Move::Pass,
    ];
    for made in moves.iter() {
        *played.entry(made.clone()).or_insert(0) += 1;
    }
    println!("{} {} {}", played.len(), played[&Move::Pass], played[&Move::Say(String::from("knock"))]);
    println!("{:?} {:?}", played.get(&Move::Play(Suit::Cups, 2)), played.get(&Move::Play(Suit::Coins, 2)));
    println!("{:?}", played.get(&Move::Swap { from: 2, to: 1 }));

    // structs: field by field
    let mut board: HashMap<Square, &str> = HashMap::new();
    let mut square = Square { file: 'e', rank: 2 };
    board.insert(square, "pawn");
    square.rank = 4;
    println!("{:?} {:?}", board.get(&Square { file: 'e', rank: 2 }), board.get(&square));
    board.insert(square, "pawn, moved");
    println!("{} {:?}", board.len(), board.get(&square));
    let mut seated: HashSet<Seat> = HashSet::new();
    let seat = Seat { table: 4, guest: String::from("Ines"), wants: vec![Suit::Cups] };
    println!("{} {}", seated.insert(seat.clone()), seated.insert(seat.clone()));
    let mut other = seat.clone();
    other.wants.push(Suit::Swords);
    println!("{} {} {}", seated.contains(&seat), seated.contains(&other), seated.insert(other));

    // behind a generic function
    println!("{} {}", distinct(&[3, 1, 3, 3, 1]), distinct(&["a", "b", "a"]));
    println!("{} {}", distinct(&moves), distinct(&[Suit::Cups; 5]));
    println!("{:?} {:?}", first_repeat(vec!['x', 'y', 'z', 'y', 'x']), first_repeat(vec![1.5f32 as i32, 2, 3]));
    println!("{:?}", first_repeat(vec![String::from("ebb"), String::from("flow"), String::from("ebb")]));

    // maps and sets inside other things
    let mut routes: HashMap<&str, HashSet<&str>> = HashMap::new();
    for (from, to) in [("quay", "bar"), ("quay", "spit"), ("bar", "spit"), ("quay", "bar")] {
        routes.entry(from).or_default().insert(to);
    }
    println!("{} {}", routes["quay"].len(), routes["bar"].contains("spit"));
    if let Some(from_bar) = routes.get_mut("bar") {
        from_bar.insert("wreck");
    }
    println!("{:?}", routes.get("bar").map(|to| to.len()));
    let copy = routes.clone();
    routes.get_mut("quay").unwrap().clear();
    println!("{} {} {}", copy == routes, copy["quay"].len(), routes["quay"].len());
}
