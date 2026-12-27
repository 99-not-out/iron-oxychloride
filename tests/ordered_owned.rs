// What a BTreeMap and a BTreeSet own, they drop: when it is replaced, taken out, or left
// behind. And a map can be taken, swapped and assigned to like anything else.

use std::collections::{BTreeMap, BTreeSet};
use std::rc::Rc;

#[derive(Debug, PartialEq, Eq, PartialOrd, Ord, Clone)]
struct Tag(u8);

impl Drop for Tag {
    fn drop(&mut self) {
        println!("    tag {} off", self.0);
    }
}

#[derive(Debug)]
struct Load(&'static str);

impl Drop for Load {
    fn drop(&mut self) {
        println!("    load {} down", self.0);
    }
}

#[derive(Debug, Default)]
struct Wharf {
    stacks: BTreeMap<u8, Vec<u8>>,
    names: BTreeSet<String>,
}

fn emptied(stacks: &mut BTreeMap<u8, Vec<u8>>) -> BTreeMap<u8, Vec<u8>> {
    std::mem::take(stacks)
}

fn reset(stacks: &mut BTreeMap<u8, Vec<u8>>) {
    *stacks = BTreeMap::from([(0, vec![])]);
}

fn main() {
    println!("keys and values");
    let mut held: BTreeMap<Tag, Load> = BTreeMap::new();
    held.insert(Tag(2), Load("b"));
    held.insert(Tag(1), Load("a"));
    held.insert(Tag(3), Load("c"));
    println!("  again");
    let before = held.insert(Tag(2), Load("B"));
    println!("  {:?}", before);
    drop(before);
    println!("  remove");
    let gone = held.remove(&Tag(1));
    println!("  {:?}", gone);
    drop(gone);
    println!("  entry");
    held.entry(Tag(3)).or_insert(Load("unused"));
    println!("  entry of a new key");
    held.entry(Tag(4)).or_insert_with(|| Load("d"));
    println!("  extend");
    held.extend([(Tag(4), Load("D")), (Tag(5), Load("e"))]);
    println!("  retain");
    held.retain(|tag, _| tag.0 != 3);
    println!("  pop");
    let last = held.pop_last();
    println!("  {:?}", last.as_ref().map(|(tag, load)| (tag.0, load.0)));
    drop(last);
    println!("  split");
    let upper = held.split_off(&Tag(4));
    println!("  {} and {}", held.len(), upper.len());
    drop(upper);
    println!("  clear");
    held.insert(Tag(9), Load("z"));
    held.clear();
    println!("  {}", held.len());

    println!("append");
    let mut left: BTreeMap<Tag, Load> = BTreeMap::new();
    left.insert(Tag(1), Load("l1"));
    left.insert(Tag(2), Load("l2"));
    let mut right: BTreeMap<Tag, Load> = BTreeMap::new();
    right.insert(Tag(2), Load("r2"));
    right.insert(Tag(3), Load("r3"));
    left.append(&mut right);
    println!("  {:?}", left.values().map(|load| load.0).collect::<Vec<_>>());
    println!("  {}", right.len());
    drop(left);

    println!("collected");
    let pairs = vec![(Tag(7), Load("first")), (Tag(8), Load("only")), (Tag(7), Load("second"))];
    let made: BTreeMap<Tag, Load> = pairs.into_iter().collect();
    println!("  {:?}", made.values().map(|load| load.0).collect::<Vec<_>>());
    drop(made);

    println!("sets");
    let mut tags: BTreeSet<Tag> = BTreeSet::new();
    tags.insert(Tag(5));
    tags.insert(Tag(6));
    println!("  one it has");
    println!("  {}", tags.insert(Tag(5)));
    println!("  replace");
    let old = tags.replace(Tag(6));
    println!("  {:?}", old);
    drop(old);
    println!("  take");
    let taken = tags.take(&Tag(5));
    drop(taken);
    println!("  remove");
    println!("  {}", tags.remove(&Tag(6)));
    tags.extend([Tag(1), Tag(2), Tag(1)]);
    println!("  retain");
    tags.retain(|tag| tag.0 > 1);
    println!("  clones");
    let more: BTreeSet<Tag> = [Tag(2), Tag(3)].into_iter().collect();
    let both = &tags | &more;
    println!("  {:?}", both);
    drop(both);
    println!("  first");
    let first = tags.pop_first();
    drop(first);
    println!("  end of sets");
    drop(tags);
    drop(more);

    println!("shared");
    let chart = Rc::new(String::from("chart"));
    let mut copies: BTreeMap<u8, Rc<String>> = BTreeMap::new();
    for n in 0..3 {
        copies.insert(n, Rc::clone(&chart));
    }
    println!("  {}", Rc::strong_count(&chart));
    copies.insert(1, Rc::clone(&chart));
    println!("  {}", Rc::strong_count(&chart));
    let cloned = copies.clone();
    println!("  {}", Rc::strong_count(&chart));
    copies.pop_first();
    copies.remove(&2);
    println!("  {}", Rc::strong_count(&chart));
    drop(cloned);
    println!("  {}", Rc::strong_count(&chart));
    copies.clear();
    println!("  {}", Rc::strong_count(&chart));

    println!("taken and assigned");
    let mut wharf = Wharf::default();
    wharf.stacks.insert(2, vec![1, 2]);
    wharf.stacks.insert(1, vec![9]);
    wharf.names.insert(String::from("east"));
    let was = emptied(&mut wharf.stacks);
    println!("  {:?} {:?}", was, wharf.stacks);
    wharf.stacks.insert(5, vec![5]);
    println!("  {:?} {:?}", was, wharf.stacks);
    reset(&mut wharf.stacks);
    println!("  {:?}", wharf);
    let mut other: BTreeMap<u8, Vec<u8>> = BTreeMap::from([(7, vec![7, 7])]);
    std::mem::swap(&mut wharf.stacks, &mut other);
    other.insert(3, vec![3]);
    wharf.stacks.get_mut(&7).unwrap().push(8);
    println!("  {:?} {:?}", wharf.stacks, other);
    let previous = std::mem::replace(&mut wharf.names, BTreeSet::from([String::from("west"), String::from("north")]));
    println!("  {:?} {:?}", previous, wharf.names);
    let copy = wharf.stacks.clone();
    wharf.stacks.get_mut(&7).unwrap().clear();
    wharf.stacks.insert(0, vec![]);
    println!("  {:?} {:?}", copy, wharf.stacks);
    let mut names = wharf.names.clone();
    names.insert(String::from("quay"));
    println!("  {:?} {:?} {}", names, wharf.names, names == wharf.names);
    wharf.names = names;
    println!("  {:?}", wharf.names);
    wharf.stacks.clone_from(&other);
    println!("  {:?}", wharf.stacks);

    println!("many");
    let mut big: BTreeMap<u32, u32> = BTreeMap::new();
    for n in 0..2000u32 {
        big.insert((n * 7919) % 2003, n);
    }
    println!("  {} {:?} {:?}", big.len(), big.first_key_value(), big.last_key_value());
    println!("  {}", big.keys().zip(big.keys().skip(1)).all(|(a, b)| a < b));
    for n in (0..2003u32).step_by(3) {
        big.remove(&n);
    }
    println!("  {} {:?}", big.len(), big.range(10..20).map(|(k, _)| *k).collect::<Vec<_>>());
    let mut down: BTreeSet<i64> = BTreeSet::new();
    for n in (0..1500).rev() {
        down.insert(n * 2);
    }
    for n in 0..1500 {
        down.insert(n * 2 + 1);
    }
    let mut popped = 0i64;
    while let Some(low) = down.pop_first() {
        popped += low;
        if let Some(high) = down.pop_last() {
            popped -= high;
        }
    }
    println!("  {} {}", popped, down.len());
    println!("end");
}
