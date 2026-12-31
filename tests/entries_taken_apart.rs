// The entry of a map that is matched: the place is taken, or it is not.
use std::collections::btree_map::{self, BTreeMap};
use std::collections::hash_map::{Entry, HashMap, OccupiedEntry, VacantEntry};

#[derive(Debug, PartialEq)]
struct Coat {
    owner: String,
    pockets: u8,
}

fn hang(pegs: &mut HashMap<u32, Coat>, peg: u32, owner: &str) -> Result<u8, String> {
    match pegs.entry(peg) {
        Entry::Occupied(taken) => Err(format!("{} has peg {}", taken.get().owner, taken.key())),
        Entry::Vacant(free) => {
            println!("peg {} is free", free.key());
            let coat = free.insert(Coat {
                owner: owner.to_string(),
                pockets: 2,
            });
            coat.pockets += 1;
            Ok(coat.pockets)
        }
    }
}

fn swap_owner(mut taken: OccupiedEntry<'_, u32, Coat>, owner: &str) -> String {
    let old = std::mem::replace(&mut taken.get_mut().owner, owner.to_string());
    taken.get_mut().pockets = 9;
    old
}

fn fill(free: VacantEntry<'_, u32, Coat>) -> u32 {
    let peg = *free.key();
    free.insert(Coat {
        owner: "nobody".into(),
        pockets: 0,
    });
    peg
}

fn tally<'a>(words: &[&'a str]) -> BTreeMap<&'a str, Vec<usize>> {
    let mut places = BTreeMap::new();
    for (at, word) in words.iter().enumerate() {
        match places.entry(*word) {
            btree_map::Entry::Vacant(new) => {
                new.insert(vec![at]);
            }
            btree_map::Entry::Occupied(mut seen) => seen.get_mut().push(at),
        }
    }
    places
}

fn main() {
    let mut pegs = HashMap::new();
    println!("{:?}", hang(&mut pegs, 4, "Ida"));
    println!("{:?}", hang(&mut pegs, 4, "Joe"));
    println!("{:?}", hang(&mut pegs, 7, "Joe"));

    if let Entry::Occupied(taken) = pegs.entry(4) {
        println!("was {}'s", swap_owner(taken, "Kit"));
    }
    if let Entry::Vacant(free) = pegs.entry(1) {
        println!("filled {}", fill(free));
    }
    println!("{:?} {:?}", pegs[&4], pegs[&1]);

    match pegs.entry(7) {
        Entry::Occupied(mut taken) => {
            let old = taken.insert(Coat {
                owner: "Lee".into(),
                pockets: 1,
            });
            println!("{old:?} made way for {:?}", taken.get());
            let (peg, coat) = taken.remove_entry();
            println!("{peg} is free again, {} pockets", coat.pockets);
        }
        Entry::Vacant(_) => unreachable!(),
    }
    let gone = match pegs.entry(1) {
        Entry::Occupied(taken) => Some(taken.remove()),
        _ => None,
    };
    println!("{:?} {}", gone.map(|coat| coat.owner), pegs.len());
    println!("{}", matches!(pegs.entry(1), Entry::Vacant(_)));

    let seen = pegs.entry(30).insert_entry(Coat {
        owner: "Moe".into(),
        pockets: 5,
    });
    println!("{} {}", seen.key(), seen.get().pockets);
    let coat = seen.into_mut();
    coat.pockets -= 1;
    println!("{:?}", pegs.get(&30));

    let mut places = tally(&["so", "it", "was", "so", "it", "so"]);
    println!("{places:?}");
    let first = places.first_entry().unwrap();
    println!("{} {:?}", first.key(), first.get());
    println!("{:?}", first.remove_entry());
    if let Some(mut last) = places.last_entry() {
        last.get_mut().clear();
    }
    println!("{places:?} {:?}", places.last_entry().map(|e| e.remove()));
    let free = match places.entry("tea") {
        btree_map::Entry::Vacant(free) => free.into_key(),
        btree_map::Entry::Occupied(taken) => taken.key(),
    };
    println!("{free} {}", places.len());
    println!("{:?}", BTreeMap::<u8, u8>::new().first_entry().is_none());
    println!("{:?} {:?}", places.entry("was"), pegs.entry(8));
    println!("{:?} {:#?}", places.first_entry(), pegs.entry(30));
}
