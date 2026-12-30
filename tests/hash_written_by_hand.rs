// A program can say how a type of its own is hashed, which goes with what it
// says is equal: two values that are equal have to hash alike, and a map or
// a set then keeps them as one.

use std::collections::hash_map::DefaultHasher;
use std::collections::{HashMap, HashSet};
use std::hash::{Hash, Hasher};

// A call sign is the same call sign in capitals.
#[derive(Debug, Clone)]
struct CallSign(String);

impl PartialEq for CallSign {
    fn eq(&self, other: &Self) -> bool {
        self.0.eq_ignore_ascii_case(&other.0)
    }
}

impl Eq for CallSign {}

impl Hash for CallSign {
    fn hash<H: Hasher>(&self, state: &mut H) {
        for byte in self.0.bytes() {
            state.write_u8(byte.to_ascii_lowercase());
        }
    }
}

// A bearing is kept in degrees, and is the same bearing a full turn on.
#[derive(Debug, Clone, Copy)]
enum Bearing {
    Degrees(u32),
    North,
}

impl Bearing {
    fn degrees(self) -> u32 {
        match self {
            Bearing::Degrees(d) => d % 360,
            Bearing::North => 0,
        }
    }
}

impl PartialEq for Bearing {
    fn eq(&self, other: &Self) -> bool {
        self.degrees() == other.degrees()
    }
}

impl Eq for Bearing {}

impl Hash for Bearing {
    fn hash<H: Hasher>(&self, state: &mut H) {
        self.degrees().hash(state);
    }
}

// One that derives both from what it holds.
#[derive(Debug, Clone, PartialEq, Eq, Hash)]
struct Fix {
    from: CallSign,
    bearing: Bearing,
    miles: u8,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
enum Mark {
    Buoy,
    Beacon(u8),
    Wreck { charted: bool },
}

fn hashed<T: Hash>(value: &T) -> u64 {
    let mut hasher = DefaultHasher::new();
    value.hash(&mut hasher);
    hasher.finish()
}

fn sign(text: &str) -> CallSign {
    CallSign(text.to_string())
}

fn main() {
    // equal values hash alike, by hand and derived
    println!("{}", hashed(&sign("gbtt")) == hashed(&sign("GBTT")));
    println!("{}", hashed(&sign("gbtt")) == hashed(&sign("gbtu")));
    println!("{}", hashed(&Bearing::North) == hashed(&Bearing::Degrees(720)));
    println!("{}", hashed(&Bearing::Degrees(90)) == hashed(&Bearing::Degrees(91)));
    let fix = Fix { from: sign("mzbn"), bearing: Bearing::Degrees(450), miles: 3 };
    let again = Fix { from: sign("MZBN"), bearing: Bearing::Degrees(90), miles: 3 };
    let other = Fix { from: sign("MZBN"), bearing: Bearing::Degrees(90), miles: 4 };
    println!("{} {}", hashed(&fix) == hashed(&again), hashed(&fix) == hashed(&other));
    println!("{} {}", hashed(&Mark::Buoy) == hashed(&Mark::Buoy), hashed(&Mark::Buoy) == hashed(&Mark::Beacon(0)));
    println!("{}", hashed(&Mark::Wreck { charted: true }) == hashed(&Mark::Wreck { charted: false }));
    println!("{}", hashed(&vec![sign("a"), sign("b")]) == hashed(&vec![sign("A"), sign("B")]));
    println!("{}", hashed(&(sign("a"), 1u8)) == hashed(&(sign("A"), 1u8)));
    println!("{}", hashed(&Some(Bearing::North)) == hashed(&Some(Bearing::Degrees(360))));
    println!("{}", hashed(&"lee") == hashed(&String::from("lee")));
    println!("{}", hashed(&[1u8, 2]) == hashed(&vec![1u8, 2]));

    // a map keyed by them
    let mut ships: HashMap<CallSign, &str> = HashMap::new();
    ships.insert(sign("gbtt"), "the mail boat");
    ships.insert(sign("GBTT"), "the mail boat, again");
    ships.insert(sign("mzbn"), "the tender");
    println!("{} {:?}", ships.len(), ships.get(&sign("Gbtt")));
    println!("{} {}", ships.contains_key(&sign("MZBN")), ships.contains_key(&sign("zzzz")));
    println!("{:?}", ships.remove(&sign("MzBn")));
    *ships.entry(sign("gBtT")).or_insert("nobody") = "the mail boat, renamed";
    println!("{} {:?}", ships.len(), ships[&sign("gbtt")]);

    let mut sightings: HashMap<Bearing, u32> = HashMap::new();
    for bearing in [Bearing::North, Bearing::Degrees(360), Bearing::Degrees(45), Bearing::Degrees(405)] {
        *sightings.entry(bearing).or_insert(0) += 1;
    }
    let mut counts: Vec<(u32, u32)> = sightings.iter().map(|(b, n)| (b.degrees(), *n)).collect();
    counts.sort();
    println!("{:?}", counts);

    // a set of them
    let mut heard: HashSet<CallSign> = HashSet::new();
    println!("{} {} {}", heard.insert(sign("gbtt")), heard.insert(sign("GBTT")), heard.insert(sign("mzbn")));
    println!("{} {}", heard.len(), heard.contains(&sign("Mzbn")));
    let others: HashSet<CallSign> = [sign("MZBN"), sign("wxyz")].into_iter().collect();
    let mut both: Vec<String> = heard.intersection(&others).map(|s| s.0.to_lowercase()).collect();
    both.sort();
    println!("{:?}", both);
    println!("{}", heard.is_subset(&others));

    // and what derives from them, as a key
    let mut fixes: HashMap<Fix, u8> = HashMap::new();
    fixes.insert(fix.clone(), 1);
    fixes.insert(again.clone(), 2);
    fixes.insert(other.clone(), 3);
    println!("{} {:?} {:?}", fixes.len(), fixes.get(&fix), fixes.get(&other));
    let marks: HashSet<Mark> =
        [Mark::Buoy, Mark::Beacon(1), Mark::Buoy, Mark::Wreck { charted: true }, Mark::Beacon(1)].into_iter().collect();
    println!("{} {}", marks.len(), marks.contains(&Mark::Wreck { charted: true }));
    let pairs: HashSet<(CallSign, Bearing)> =
        [(sign("a"), Bearing::North), (sign("A"), Bearing::Degrees(0)), (sign("a"), Bearing::Degrees(1))]
            .into_iter()
            .collect();
    println!("{}", pairs.len());
    let rows: HashSet<Vec<Bearing>> =
        [vec![Bearing::North], vec![Bearing::Degrees(360)], vec![]].into_iter().collect();
    println!("{}", rows.len());
}
