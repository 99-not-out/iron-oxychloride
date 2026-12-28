// `{:?}` of an iterator that the argument makes from a collection or a
// string: what is written is the items that it would give, with the name of
// the iterator around them where rustc writes one.

use std::collections::{BTreeMap, BTreeSet, HashMap, HashSet};
use std::fmt;
use std::rc::Rc;

struct Stores {
    casks: BTreeMap<String, u32>,
}

impl Stores {
    fn draw(&mut self, what: &str, pints: u32) -> Result<u32, String> {
        if !self.casks.contains_key(what) {
            return Err(format!("{what}: not one of {:?}", self.casks.keys()));
        }
        if self.casks[what] < pints {
            return Err(format!("{what}: {pints} asked of {:?}", self.casks.values()));
        }
        let left = self.casks.get_mut(what).unwrap();
        *left -= pints;
        Ok(*left)
    }
}

// one that holds an iterator, and says of it what it chooses to
struct Watch<'a> {
    hours: std::slice::Iter<'a, u8>,
}

impl fmt::Debug for Watch<'_> {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        write!(f, "Watch of {}", self.hours.len())
    }
}

fn main() {
    // a Vec, a slice, an array
    let mut lamps = vec![30, 45, 60];
    let wicks = [7u8, 9];
    println!("{:?}", lamps.iter());
    println!("{:?} {:?}", lamps[1..].iter(), wicks.iter());
    println!("{:?}", lamps.iter_mut());
    println!("{:?} {:?}", lamps.clone().into_iter(), wicks.into_iter());
    println!("{:?}", (&lamps).into_iter());
    println!("{:?}", (&mut lamps).into_iter());
    let lent = &lamps;
    let shared = Rc::new(vec!["oil", "tar"]);
    println!("{:?} {:?} {:?}", lent.iter(), lent.into_iter(), shared.iter());
    println!("{:?}", Vec::<bool>::new().iter());
    println!("{:?}", lamps.drain(1..));
    println!("and then {:?}", lamps);

    // a map: the items, and nothing around them
    let mut stores = Stores { casks: BTreeMap::new() };
    stores.casks.insert(String::from("oil"), 40);
    stores.casks.insert(String::from("water"), 90);
    println!("{:?} {:?}", stores.casks.keys(), stores.casks.values());
    println!("{:?}", stores.casks.iter());
    println!("{:?}", stores.casks.values_mut());
    println!("{:?}", stores.casks.iter_mut());
    println!("{:?} {:?}", (&stores.casks).into_iter(), stores.casks.clone().into_iter());
    println!("{:?} {:?}", stores.casks.clone().into_keys(), stores.casks.clone().into_values());
    println!("{:?} {:?} {:?}", stores.draw("oil", 15), stores.draw("rum", 1), stores.draw("water", 100));
    let mut flags = HashMap::new();
    flags.insert('q', "quarantine");
    println!("{:?} {:?} {:?}", flags.keys(), flags.values(), flags.iter());
    println!("{:?}", flags.values_mut());
    println!("{:?}", flags.clone().into_iter());

    // a set
    let bells: BTreeSet<u8> = [8, 2, 4].into_iter().collect();
    let fog: HashSet<&str> = ["horn"].into_iter().collect();
    println!("{:?} {:?} {:?}", bells.iter(), fog.iter(), fog.clone().into_iter());

    // a string
    let name = "Skerry né";
    println!("{:?}", name.chars());
    println!("{:?}", name[7..].bytes());
    println!("{:?}", String::from("ok").chars());

    // laid out over lines, and with what is asked of each item
    println!("{:#?}", lamps.iter());
    println!("{:#?}", stores.casks.iter());
    println!("{:#?}", "né".chars());
    println!("{:#?}", "é".bytes());
    println!("{:#?} {:#?}", bells.iter(), Vec::<u8>::new().iter());
    println!("{:4?}|{:<4?}|{:+?}|{:04?}", wicks.iter(), stores.casks.values(), bells.iter(), "né".bytes());

    // made once, however often it is written
    let mut asked = 0;
    let mut tally = || {
        asked += 1;
        vec![asked, asked * 2]
    };
    println!("{0:?} {0:#?} {0:?}", tally().iter());
    println!("{asked} {:?} {name:?}", tally().into_iter(), name = name.chars());
    let logged = format!("{:?}{:?}", bells.iter(), fog.iter());
    println!("{} {}", logged, logged.len());

    // and what holds one writes what it will
    let hours = [0u8, 4, 8];
    let watch = Watch { hours: hours.iter() };
    println!("{:?} {:?}", watch, Some(&watch));
}
