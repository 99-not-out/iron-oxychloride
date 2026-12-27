// Two keys that compare as equal are one key to a BTreeMap, whatever else is in them. Which
// of the two the map is left holding depends on the way the second one came in.

use std::cmp::Ordering;
use std::collections::{BTreeMap, BTreeSet};

// one berth to a number, whichever ship is in it
#[derive(Debug, Clone)]
struct Berth {
    ship: &'static str,
    number: u8,
}

impl Berth {
    fn same_place(&self, other: &Berth) -> bool {
        self.number == other.number
    }
}

impl Ord for Berth {
    fn cmp(&self, other: &Self) -> Ordering {
        if self.same_place(other) {
            Ordering::Equal
        } else if self.number < other.number {
            Ordering::Less
        } else {
            Ordering::Greater
        }
    }
}

impl PartialOrd for Berth {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}

impl PartialEq for Berth {
    fn eq(&self, other: &Self) -> bool {
        self.same_place(other)
    }
}

impl Eq for Berth {}

fn berth(number: u8, ship: &'static str) -> Berth {
    Berth { number, ship }
}

// in order of length alone, though `==` reads every letter
#[derive(Debug, PartialEq, Eq, Clone)]
struct Rope(&'static str);

impl PartialOrd for Rope {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}

impl Ord for Rope {
    fn cmp(&self, other: &Self) -> Ordering {
        self.0.len().cmp(&other.0.len())
    }
}

fn main() {
    println!("maps");
    let mut dock: BTreeMap<Berth, char> = BTreeMap::new();
    dock.insert(berth(1, "Tern"), 'a');
    println!("{:?}", dock.insert(berth(1, "Gannet"), 'b'));
    println!("{:?}", dock);
    println!("{:?}", dock.get_key_value(&berth(1, "?")));
    println!("{:?}", dock.first_key_value());
    *dock.entry(berth(1, "Skua")).or_insert('z') = 'c';
    println!("{:?}", dock);
    println!("{:?}", dock.entry(berth(1, "Petrel")).key());
    println!("{:?}", dock.entry(berth(6, "Petrel")).key());
    dock.entry(berth(1, "Fulmar")).and_modify(|mark| *mark = 'd').or_insert('y');
    println!("{:?}", dock);
    dock.extend([(berth(1, "Shag"), 'e'), (berth(2, "Auk"), 'f')]);
    println!("{:?}", dock);
    let mut more = BTreeMap::from([(berth(2, "Diver"), 'g'), (berth(3, "Scoter"), 'h'), (berth(3, "Eider"), 'i')]);
    println!("{:?}", more);
    dock.append(&mut more);
    println!("{:?} {:?}", dock, more);
    let gathered: BTreeMap<Berth, char> =
        vec![(berth(5, "Knot"), 'l'), (berth(4, "Ruff"), 'm'), (berth(5, "Dunlin"), 'n')].into_iter().collect();
    println!("{:?}", gathered);
    let from_iter = BTreeMap::from_iter([(berth(5, "Stint"), 'o'), (berth(5, "Reeve"), 'p')]);
    println!("{:?}", from_iter);
    println!("{:?}", dock.remove_entry(&berth(2, "?")));
    println!("{} {}", dock.contains_key(&berth(3, "?")), dock.contains_key(&berth(2, "?")));
    println!("{:?}", dock.range(berth(1, "?")..=berth(3, "?")).map(|(at, _)| at.ship).collect::<Vec<_>>());
    println!("{:?}", dock.pop_last());

    println!("sets");
    let mut quay: BTreeSet<Berth> = BTreeSet::new();
    println!("{}", quay.insert(berth(1, "Wigeon")));
    println!("{}", quay.insert(berth(1, "Teal")));
    println!("{:?}", quay);
    println!("{:?}", quay.get(&berth(1, "?")));
    println!("{:?}", quay.replace(berth(1, "Smew")));
    println!("{:?}", quay.replace(berth(4, "Pochard")));
    println!("{:?}", quay);
    quay.extend([berth(1, "Garganey"), berth(2, "Shoveler")]);
    println!("{:?}", quay);
    let other = BTreeSet::from([berth(2, "Pintail"), berth(3, "Gadwall"), berth(3, "Mallard")]);
    println!("{:?}", other);
    println!("{:?}", quay.union(&other).map(|at| at.ship).collect::<Vec<_>>());
    println!("{:?}", other.union(&quay).map(|at| at.ship).collect::<Vec<_>>());
    println!("{:?}", quay.intersection(&other).collect::<Vec<_>>());
    println!("{:?}", other.intersection(&quay).collect::<Vec<_>>());
    println!("{:?}", quay.difference(&other).map(|at| at.ship).collect::<Vec<_>>());
    println!("{:?}", quay.symmetric_difference(&other).map(|at| at.ship).collect::<Vec<_>>());
    println!("{:?}", &quay | &other);
    println!("{:?}", &quay & &other);
    println!("{:?}", &quay - &other);
    println!("{:?}", &quay ^ &other);
    println!("{} {} {}", quay.is_subset(&other), quay.contains(&berth(2, "?")), quay.is_disjoint(&other));
    let collected: BTreeSet<Berth> = [berth(9, "Merganser"), berth(8, "Goldeneye"), berth(9, "Scaup")].into_iter().collect();
    println!("{:?}", collected);
    let mut tail = BTreeSet::from([berth(1, "Shelduck"), berth(7, "Brent")]);
    quay.append(&mut tail);
    println!("{:?} {:?}", quay, tail);
    println!("{:?}", quay.take(&berth(7, "?")));
    println!("{:?} {:?}", quay.first(), quay.last());

    println!("equal, and in order");
    let coil = BTreeSet::from([Rope("hemp"), Rope("sisal")]);
    let spare = BTreeSet::from([Rope("jute"), Rope("nylon")]);
    println!("{} {:?}", coil == spare, coil.cmp(&spare));
    println!("{} {}", coil.contains(&Rope("flax")), coil.contains(&Rope("cotton")));
    let lengths = BTreeMap::from([(Rope("hemp"), 1)]);
    let again = BTreeMap::from([(Rope("jute"), 1)]);
    println!("{} {:?} {} {}", lengths == again, lengths.cmp(&again), lengths < again, lengths <= again);
    println!("{:?} {:?}", lengths.get(&Rope("flax")), lengths.get(&Rope("manila")));
    let same = BTreeSet::from([berth(1, "Scoter"), berth(2, "Eider")]);
    let alike = BTreeSet::from([berth(1, "Smew"), berth(2, "Teal")]);
    println!("{} {:?} {}", same == alike, same.cmp(&alike), same != alike);
    let longer = BTreeSet::from([berth(1, "Smew"), berth(2, "Teal"), berth(3, "Knot")]);
    println!("{} {:?} {:?}", same < longer, same.cmp(&longer), longer.partial_cmp(&same));
}
