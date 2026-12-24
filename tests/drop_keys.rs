// A map owns its keys as well as its values, and a set its elements.

use std::collections::{HashMap, HashSet};
use std::rc::Rc;

#[derive(PartialEq, Eq, Hash)]
struct Peg {
    hole: u8,
    mark: &'static str,
}

impl Drop for Peg {
    fn drop(&mut self) {
        println!("  peg {} ({}) pulled", self.hole, self.mark);
    }
}

fn peg(hole: u8, mark: &'static str) -> Peg {
    Peg { hole, mark }
}

fn main() {
    println!("a map keeps the key it has");
    {
        let mut board: HashMap<Peg, &'static str> = HashMap::new();
        board.insert(peg(1, "first"), "jib");
        board.insert(peg(2, "first"), "main");
        println!("  two pegs in");
        let before = board.insert(peg(1, "first"), "staysail");
        println!("  was {:?}, {} pegs", before, board.len());
        let gone = board.remove(&peg(2, "first"));
        println!("  removed {:?}, {} pegs", gone, board.len());
        board.extend(vec![(peg(1, "first"), "spinnaker"), (peg(9, "first"), "trysail")]);
        println!("  extended to {} pegs, {:?} on the first", board.len(), board.get(&peg(1, "first")));
        println!("  has hole 1: {}", board.contains_key(&peg(1, "first")));
        // (one at a time: a map drops what is left in it in an order of its own)
        println!("  the ninth held the {:?}", board.remove(&peg(9, "first")));
        println!("  end of the block");
    }

    println!("an entry is given a key too");
    {
        let mut board: HashMap<Peg, u32> = HashMap::new();
        *board.entry(peg(3, "new")).or_insert(0) += 1;
        println!("  one entry");
        *board.entry(peg(3, "new")).or_insert(0) += 1;
        println!("  the same entry: {:?}", board.values().collect::<Vec<_>>());
        board.entry(peg(4, "new")).or_insert_with(|| 9);
        board.entry(peg(4, "new")).and_modify(|n| *n += 1).or_default();
        // an entry that is there has no use for the key it was asked for with
        board.entry(peg(4, "new")).or_insert_with(|| 0);
        println!("  asked for again");
        board.entry(peg(4, "new")).or_insert_with_key(|peg| peg.hole as u32);
        println!("  and again");
        let mut counts: Vec<u32> = board.values().copied().collect();
        counts.sort();
        println!("  {:?}", counts);
        board.retain(|peg, _| peg.hole != 3);
        println!("  kept {}", board.len());
        board.clear();
        println!("  cleared");
        // the key that was not wanted goes before the value that was not
        let mut hung: HashMap<Peg, Peg> = HashMap::new();
        hung.entry(peg(8, "key")).or_insert(peg(80, "value"));
        println!("  hung");
        hung.entry(peg(8, "key")).or_insert(peg(81, "spare"));
        println!("  hung again: {}", hung.len());
    }

    println!("a set keeps the element it has");
    {
        let mut rack: HashSet<Peg> = HashSet::new();
        println!("  {}", rack.insert(peg(5, "first")));
        println!("  {}", rack.insert(peg(5, "first")));
        println!("  {}", rack.insert(peg(6, "first")));
        println!("  {} then {}", rack.remove(&peg(6, "first")), rack.remove(&peg(6, "first")));
        rack.extend(vec![peg(5, "first"), peg(7, "first")]);
        println!("  extended to {}", rack.len());
        let taken = rack.take(&peg(7, "first"));
        println!("  took one: {}", taken.is_some());
        drop(taken);
        rack.retain(|peg| peg.hole > 5);
        println!("  kept {}", rack.len());
    }

    println!("which of two equal keys");
    {
        let first = Rc::new(String::from("quay"));
        let second = Rc::new(String::from("quay"));
        let mut berths: HashMap<Rc<String>, u32> = HashMap::new();
        berths.insert(Rc::clone(&first), 1);
        berths.insert(Rc::clone(&second), 2);
        // the value is new, the key is the one that was there
        println!("  {:?} {} {}", berths.get(&first), Rc::strong_count(&first), Rc::strong_count(&second));
        let held = berths.keys().next().unwrap();
        println!("  {} {}", Rc::ptr_eq(held, &first), Rc::ptr_eq(held, &second));
        berths.remove(&second);
        println!("  {} {}", Rc::strong_count(&first), Rc::strong_count(&second));
        let mut moorings: HashSet<Rc<String>> = HashSet::new();
        moorings.insert(Rc::clone(&first));
        moorings.insert(Rc::clone(&second));
        println!("  {} {}", Rc::strong_count(&first), Rc::strong_count(&second));
        let old = moorings.replace(Rc::clone(&second));
        println!("  {} {} {}", Rc::strong_count(&first), Rc::strong_count(&second), old.is_some());
        drop(old);
        println!("  {} {}", Rc::strong_count(&first), Rc::strong_count(&second));
        println!("  {}", moorings.remove(&first));
        println!("  {} {}", Rc::strong_count(&first), Rc::strong_count(&second));
    }

    println!("extending over what is there");
    {
        let mut locker: HashMap<u8, Peg> = HashMap::new();
        locker.insert(4, peg(4, "old"));
        locker.extend(vec![(4, peg(4, "new"))]);
        println!("  {} in the locker", locker.len());
        let tag = Rc::new(String::from("tag"));
        let mut tags: HashMap<u8, Rc<String>> = HashMap::new();
        tags.insert(1, Rc::clone(&tag));
        tags.extend([(1, Rc::clone(&tag)), (2, Rc::clone(&tag))]);
        println!("  {} tags, {} hold it", tags.len(), Rc::strong_count(&tag));
    }

    println!("pointers as keys");
    {
        let north = Rc::new(String::from("north"));
        let south = Rc::new(String::from("south"));
        let mut bearings: HashMap<Rc<String>, u32> = HashMap::new();
        bearings.insert(Rc::clone(&north), 0);
        bearings.insert(Rc::clone(&south), 180);
        println!("  {} {}", Rc::strong_count(&north), Rc::strong_count(&south));
        bearings.insert(Rc::clone(&north), 360);
        println!("  {} {:?}", Rc::strong_count(&north), bearings.get(&north));
        // found by a pointer to an equal string, not only by the same pointer
        let other = Rc::new(String::from("south"));
        println!("  {:?} {}", bearings.get(&other), bearings.contains_key(&Rc::new(String::from("east"))));
        bearings.remove(&other);
        println!("  {} {}", Rc::strong_count(&south), bearings.len());
        let mut seen: HashSet<Rc<String>> = HashSet::new();
        seen.insert(Rc::clone(&north));
        seen.insert(Rc::clone(&north));
        seen.insert(other);
        println!("  {} {}", Rc::strong_count(&north), seen.len());
        for (name, degrees) in bearings {
            println!("  {} at {}", name, degrees);
        }
        println!("  {}", Rc::strong_count(&north));
        drop(seen);
        println!("  {}", Rc::strong_count(&north));
    }
    println!("done");
}
