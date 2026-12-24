// Maps and sets as places: put in structs, swapped, taken, written through
// a reference, and handed to functions that change them.

use std::collections::{HashMap, HashSet};
use std::mem;
use std::path::{Path, PathBuf};

#[derive(Debug, Default, Clone, PartialEq)]
struct Harbour {
    berths: HashMap<u8, String>,
    closed: HashSet<u8>,
    tides: Vec<HashMap<&'static str, f32>>,
}

impl Harbour {
    fn moor(&mut self, berth: u8, boat: &str) -> bool {
        if self.closed.contains(&berth) || self.berths.contains_key(&berth) {
            return false;
        }
        self.berths.insert(berth, boat.to_string());
        true
    }

    fn close(&mut self, berth: u8) -> Option<String> {
        self.closed.insert(berth);
        self.berths.remove(&berth)
    }

    // everything out, and the harbour left empty
    fn clear_out(&mut self) -> HashMap<u8, String> {
        mem::take(&mut self.berths)
    }
}

fn empty(map: &mut HashMap<u8, String>) {
    *map = HashMap::new();
}

fn refill(set: &mut HashSet<u8>, from: &[u8]) {
    *set = from.iter().copied().collect();
}

fn boats(map: &HashMap<u8, String>) -> Vec<(u8, String)> {
    let mut all: Vec<(u8, String)> = map.iter().map(|(n, boat)| (*n, boat.clone())).collect();
    all.sort();
    all
}

fn numbers(set: &HashSet<u8>) -> Vec<u8> {
    let mut all: Vec<u8> = set.iter().copied().collect();
    all.sort();
    all
}

fn main() {
    let mut port = Harbour::default();
    println!("{:?}", port);
    println!("{} {} {}", port.moor(3, "Curlew"), port.moor(3, "Petrel"), port.moor(5, "Petrel"));
    println!("{:?} {:?}", port.close(3), port.close(4));
    println!("{} {}", port.moor(3, "Gannet"), port.moor(4, "Gannet"));
    println!("{:?} {:?}", boats(&port.berths), numbers(&port.closed));

    // a clone is its own harbour
    let before = port.clone();
    port.berths.get_mut(&5).unwrap().push_str(" II");
    port.closed.remove(&4);
    println!("{:?} {:?}", boats(&before.berths), numbers(&before.closed));
    println!("{:?} {:?} {}", boats(&port.berths), numbers(&port.closed), before == port);

    // taken: what was there comes out, and an empty one is left
    let out = port.clear_out();
    println!("{:?} {} {}", boats(&out), port.berths.len(), port.berths.is_empty());
    port.berths.insert(9, String::from("Shag"));
    println!("{:?} {:?}", boats(&out), boats(&port.berths));

    // swapped and replaced
    let mut ours: HashSet<u8> = HashSet::from([1, 2]);
    let mut theirs: HashSet<u8> = HashSet::from([7]);
    mem::swap(&mut ours, &mut theirs);
    println!("{:?} {:?}", numbers(&ours), numbers(&theirs));
    let old = mem::replace(&mut ours, HashSet::from([4, 5, 6]));
    println!("{:?} {:?}", numbers(&old), numbers(&ours));
    mem::swap(&mut port.closed, &mut ours);
    println!("{:?} {:?}", numbers(&port.closed), numbers(&ours));

    // written through a reference
    let mut kept = out.clone();
    empty(&mut kept);
    println!("{} {}", kept.len(), out.len());
    refill(&mut ours, &[8, 8, 2]);
    println!("{:?}", numbers(&ours));
    let other = &mut kept;
    other.insert(1, String::from("Skua"));
    *other = out.clone();
    other.insert(2, String::from("Auk"));
    println!("{:?} {:?}", boats(&kept), boats(&out));

    // a map that may not be there, and maps in a Vec
    let mut log: Option<HashMap<&str, u32>> = None;
    println!("{:?}", log.as_ref().map(|seen| seen.len()));
    log.get_or_insert_with(HashMap::new).insert("gull", 2);
    if let Some(seen) = log.as_mut() {
        *seen.entry("gull").or_insert(0) += 5;
        seen.insert("tern", 1);
    }
    println!("{:?} {:?}", log.as_ref().map(|seen| seen["gull"]), log.map(|seen| seen.len()));
    port.tides.push(HashMap::from([("high", 4.5)]));
    port.tides.push(HashMap::new());
    port.tides[1].insert("low", 0.5);
    port.tides[0].insert("low", 1.25);
    let lows: Vec<f32> = port.tides.iter().map(|day| day["low"]).collect();
    println!("{:?} {:?}", lows, port.tides.iter().map(|day| day.len()).collect::<Vec<_>>());

    // values that are changed where they lie
    let mut crews: HashMap<&str, Vec<&str>> = HashMap::new();
    crews.insert("Curlew", vec!["Ines"]);
    crews.insert("Petrel", Vec::new());
    for (boat, crew) in crews.iter_mut() {
        crew.push(if boat.len() > 5 { "Odd" } else { "Even" });
    }
    for crew in crews.values_mut() {
        crew.insert(0, "Pilot");
    }
    if let Some(crew) = crews.get_mut("Petrel") {
        crew.retain(|name| *name != "Pilot");
    }
    let mut listed: Vec<_> = crews.iter().collect();
    listed.sort();
    println!("{:?}", listed);
    let mut marks: HashMap<char, (u8, bool)> = HashMap::from([('a', (1, false)), ('b', (2, false))]);
    for (letter, mark) in &mut marks {
        mark.0 *= 10;
        mark.1 = *letter == 'b';
    }
    marks.get_mut(&'a').unwrap().0 += 1;
    if let Some((n, seen)) = marks.get_mut(&'b') {
        *n += 2;
        *seen = !*seen;
    }
    println!("{:?} {:?}", marks[&'a'], marks[&'b']);

    // paths as keys: the same path, however it was written
    let mut sizes: HashMap<PathBuf, u64> = HashMap::new();
    sizes.insert(PathBuf::from("charts/north.txt"), 120);
    sizes.insert(Path::new("charts").join("south.txt"), 90);
    println!("{:?} {:?}", sizes.get(Path::new("charts/north.txt")), sizes.get(Path::new("charts/east.txt")));
    println!("{:?} {}", sizes.get(&PathBuf::from("charts//south.txt")), sizes.contains_key(Path::new("charts/./north.txt")));
    let folders: HashSet<&Path> = sizes.keys().filter_map(|p| p.parent()).collect();
    println!("{} {}", folders.len(), folders.contains(Path::new("charts/")));

    // the key that went in first is the key that stays, whatever is asked for
    println!("{:?} {:?}", folders.get(Path::new("charts//")), folders.get(Path::new("/charts")));
    println!("{:?}", sizes.insert(PathBuf::from("charts//north.txt"), 125));
    println!("{:?}", sizes.get_key_value(Path::new("charts/./north.txt")));
    let gone = sizes.remove_entry(Path::new("./charts/south.txt/"));
    println!("{:?} {}", gone, sizes.len());
    let mut seen: HashSet<PathBuf> = HashSet::new();
    println!("{} {}", seen.insert(PathBuf::from("logs/a")), seen.insert(PathBuf::from("logs//a")));
    println!("{:?}", seen);
    // ... unless it is replaced
    println!("{:?} {:?}", seen.replace(PathBuf::from("logs/./a")), seen);
    println!("{:?} {:?}", seen.take(Path::new("logs/a/")), seen);

    // what was drained is gone from the map, and two maps differ by a value
    let mut tally: HashMap<char, u32> = HashMap::from([('x', 1), ('y', 2)]);
    let same = tally.clone();
    let mut pairs: Vec<(char, u32)> = tally.drain().collect();
    pairs.sort();
    println!("{:?} {} {}", pairs, tally.len(), same.len());
    tally.extend(pairs);
    *tally.get_mut(&'y').unwrap() += 1;
    println!("{} {}", tally == same, tally.len() == same.len());
    for (letter, n) in &mut tally {
        *n += if *letter == 'x' { 40 } else { 400 };
    }
    println!("{} {}", tally[&'x'], tally[&'y']);

    // the keys of a clone are its own, too
    let names: HashMap<String, u8> = HashMap::from([(String::from("Skua"), 1)]);
    let mut louder: Vec<String> = names.clone().into_keys().collect();
    louder[0].push_str("!!");
    println!("{:?} {:?} {}", louder, names, names.contains_key("Skua"));
}
