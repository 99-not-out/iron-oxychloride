// A HashMap and a HashSet find a key by the `==` and the `hash` of its type,
// however the table was made: here two types have their own, which call
// things equal that are not alike, and other types are made of those two.

use std::cell::RefCell;
use std::collections::{HashMap, HashSet};
use std::hash::{Hash, Hasher};
use std::rc::Rc;
use std::sync::{LazyLock, Mutex};

// A shelf mark is the same mark however it is cased.
#[derive(Debug, Clone)]
struct Shelfmark(String);

impl Shelfmark {
    fn of(text: &str) -> Shelfmark {
        Shelfmark(text.to_string())
    }
}

impl PartialEq for Shelfmark {
    fn eq(&self, other: &Shelfmark) -> bool {
        self.0.eq_ignore_ascii_case(&other.0)
    }
}

impl Eq for Shelfmark {}

impl Hash for Shelfmark {
    fn hash<H: Hasher>(&self, state: &mut H) {
        for byte in self.0.bytes() {
            state.write_u8(byte.to_ascii_lowercase());
        }
    }
}

// A leaf is the same leaf whichever side of it is up.
#[derive(Debug, Clone, Copy)]
enum Side {
    Recto(u16),
    Verso(u16),
    Loose,
}

impl Side {
    fn leaf(&self) -> Option<u16> {
        match self {
            Side::Recto(leaf) | Side::Verso(leaf) => Some(*leaf),
            Side::Loose => None,
        }
    }
}

impl PartialEq for Side {
    fn eq(&self, other: &Side) -> bool {
        self.leaf() == other.leaf()
    }
}

impl Eq for Side {}

impl Hash for Side {
    fn hash<H: Hasher>(&self, state: &mut H) {
        self.leaf().hash(state);
    }
}

// A script is the same script whatever size it is written at: and no
// variant here holds anything that could say so by itself.
#[derive(Debug, Clone, Copy)]
enum Script {
    Uncial,
    HalfUncial,
    Textura,
    Rotunda,
    Cursive,
}

impl Script {
    fn family(&self) -> u8 {
        match self {
            Script::Uncial | Script::HalfUncial => 1,
            Script::Textura | Script::Rotunda => 2,
            Script::Cursive => 3,
        }
    }
}

impl PartialEq for Script {
    fn eq(&self, other: &Script) -> bool {
        self.family() == other.family()
    }
}

impl Eq for Script {}

impl Hash for Script {
    fn hash<H: Hasher>(&self, state: &mut H) {
        state.write_u8(self.family());
    }
}

// Derived, over those two.
#[derive(Debug, Clone, PartialEq, Eq, Hash)]
struct Citation {
    mark: Shelfmark,
    side: Side,
    line: u8,
}

// Derived, over nothing of the kind.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
enum Hand {
    Scribe,
    Corrector(u8),
    Later { century: u8 },
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
enum Ink {
    Iron,
    Carbon,
    Red,
}

#[derive(Debug, Default)]
struct Catalogue {
    lines: HashMap<Shelfmark, u32>,
    seen: HashSet<Side>,
    by_ink: HashMap<Ink, Vec<Shelfmark>>,
}

struct Index {
    places: HashMap<Shelfmark, Vec<u16>>,
}

impl Index {
    fn new() -> Index {
        Index { places: HashMap::new() }
    }

    fn note(&mut self, mark: &str, leaf: u16) {
        self.places.entry(Shelfmark::of(mark)).or_default().push(leaf);
    }
}

static LENT: Mutex<Option<HashSet<Shelfmark>>> = Mutex::new(None);
static PRICED: LazyLock<HashMap<Shelfmark, u32>> = LazyLock::new(|| {
    let mut priced = HashMap::new();
    priced.insert(Shelfmark::of("Cotton.Nero"), 40);
    priced.insert(Shelfmark::of("Harley.2253"), 25);
    priced
});

thread_local! {
    static TURNED: RefCell<HashMap<Side, u8>> = RefCell::new(HashMap::new());
}

fn tally<K: Hash + Eq + Clone>(items: &[K]) -> HashMap<K, usize> {
    let mut counts = HashMap::new();
    for item in items {
        *counts.entry(item.clone()).or_insert(0) += 1;
    }
    counts
}

fn sorted(mut words: Vec<String>) -> Vec<String> {
    words.sort();
    words
}

fn marks(set: &HashSet<Shelfmark>) -> Vec<String> {
    sorted(set.iter().map(|mark| mark.0.to_lowercase()).collect())
}

fn a_map() {
    let mut lines: HashMap<Shelfmark, u32> = HashMap::new();
    println!("{:?}", lines.insert(Shelfmark::of("Royal.12"), 30));
    println!("{:?}", lines.insert(Shelfmark::of("ROYAL.12"), 31));
    println!("{:?}", lines.insert(Shelfmark::of("Add.5"), 9));
    println!("{}", lines.len());
    println!("{:?}", lines.get(&Shelfmark::of("royal.12")));
    println!("{:?}", lines.get_key_value(&Shelfmark::of("rOyAl.12")));
    println!("{}", lines.contains_key(&Shelfmark::of("ADD.5")));
    println!("{}", lines.contains_key(&Shelfmark::of("Add.6")));
    println!("{}", lines[&Shelfmark::of("add.5")]);
    if let Some(count) = lines.get_mut(&Shelfmark::of("ADD.5")) {
        *count += 1;
    }
    *lines.entry(Shelfmark::of("royal.12")).or_insert(0) += 100;
    *lines.entry(Shelfmark::of("Sloane.1")).or_insert(0) += 100;
    println!("{:?} {:?} {:?}", lines.get(&Shelfmark::of("add.5")), lines.get(&Shelfmark::of("Royal.12")),
             lines.get(&Shelfmark::of("SLOANE.1")));
    println!("{:?}", lines.remove(&Shelfmark::of("ROYAL.12")));
    println!("{:?}", lines.remove(&Shelfmark::of("royal.12")));
    lines.retain(|mark, _| *mark != Shelfmark::of("SLOANE.1"));
    println!("{}", lines.len());

    let mut roomy: HashMap<Side, &str> = HashMap::with_capacity(8);
    roomy.insert(Side::Recto(4), "up");
    println!("{:?} {:?}", roomy.insert(Side::Verso(4), "down"), roomy.insert(Side::Loose, "out"));
    println!("{} {:?} {:?}", roomy.len(), roomy.get(&Side::Recto(4)), roomy.get(&Side::Verso(5)));

    let listed = HashMap::from([
        (Shelfmark::of("Egerton.3"), 1),
        (Shelfmark::of("EGERTON.3"), 2),
        (Shelfmark::of("Stowe.9"), 3),
    ]);
    println!("{} {:?}", listed.len(), listed.get(&Shelfmark::of("egerton.3")));

    let gathered: HashMap<Side, usize> =
        [Side::Recto(1), Side::Verso(1), Side::Verso(2), Side::Loose].into_iter().zip(0..).collect();
    println!("{} {:?} {:?}", gathered.len(), gathered.get(&Side::Recto(1)), gathered.get(&Side::Recto(2)));

    let copied = listed.clone();
    println!("{:?} {}", copied.get(&Shelfmark::of("STOWE.9")), copied == listed);
    let other = HashMap::from([(Shelfmark::of("stowe.9"), 3), (Shelfmark::of("egerton.3"), 2)]);
    println!("{} {}", other == listed, other == lines);

    let mut grown: HashMap<Shelfmark, u32> = HashMap::default();
    grown.extend(listed.iter().map(|(mark, count)| (mark.clone(), count * 10)));
    grown.extend([(Shelfmark::of("STOWE.9"), 7)]);
    println!("{} {:?}", grown.len(), grown.get(&Shelfmark::of("Stowe.9")));
    let moved: HashMap<Shelfmark, u32> = grown.drain().collect();
    println!("{} {} {:?}", grown.len(), moved.len(), moved.get(&Shelfmark::of("EGERTON.3")));
    let taken = std::mem::take(&mut grown);
    grown.insert(Shelfmark::of("Arundel.1"), 1);
    println!("{} {:?}", taken.len(), grown.get(&Shelfmark::of("ARUNDEL.1")));
    let through: HashMap<Shelfmark, u32> = moved.into_iter().filter(|(_, count)| *count > 20).collect();
    println!("{:?}", through.get(&Shelfmark::of("stowe.9")));
}

fn a_set() {
    let mut seen = HashSet::new();
    println!("{} {}", seen.insert(Shelfmark::of("Royal.12")), seen.insert(Shelfmark::of("ROYAL.12")));
    println!("{} {}", seen.insert(Shelfmark::of("Add.5")), seen.len());
    println!("{} {}", seen.contains(&Shelfmark::of("add.5")), seen.contains(&Shelfmark::of("add.6")));
    println!("{:?}", seen.get(&Shelfmark::of("royal.12")));
    println!("{:?}", seen.replace(Shelfmark::of("ROYAL.12")));
    println!("{:?}", seen.take(&Shelfmark::of("royal.12")));
    println!("{} {}", seen.remove(&Shelfmark::of("ADD.5")), seen.remove(&Shelfmark::of("ADD.5")));

    let early: HashSet<Shelfmark> =
        ["Cotton.Nero", "Harley.2253", "Royal.12"].iter().map(|mark| Shelfmark::of(mark)).collect();
    let late = HashSet::from([Shelfmark::of("HARLEY.2253"), Shelfmark::of("ROYAL.12"), Shelfmark::of("Add.5")]);
    println!("{:?}", marks(&(&early | &late)));
    println!("{:?}", marks(&(&early & &late)));
    println!("{:?}", marks(&(&early - &late)));
    println!("{:?}", marks(&(&early ^ &late)));
    let both = &early | &late;
    println!("{} {}", both.contains(&Shelfmark::of("ADD.5")), both.contains(&Shelfmark::of("COTTON.NERO")));
    let shared: HashSet<Shelfmark> = early.intersection(&late).cloned().collect();
    println!("{} {}", shared.len(), shared.contains(&Shelfmark::of("harley.2253")));
    println!("{} {}", shared.is_subset(&early), early.is_subset(&shared));
    println!("{}", early.is_disjoint(&HashSet::from([Shelfmark::of("royal.12")])));
    println!("{:?}", sorted(early.difference(&late).map(|mark| mark.0.clone()).collect()));
    println!("{}", early.symmetric_difference(&late).count());
    let copied = early.clone();
    println!("{} {}", copied.contains(&Shelfmark::of("COTTON.nero")), copied == early);
    println!("{}", late == HashSet::from([Shelfmark::of("add.5"), Shelfmark::of("royal.12"), Shelfmark::of("harley.2253")]));

    let mut roomy = HashSet::with_capacity(4);
    roomy.insert(Side::Verso(9));
    println!("{} {}", roomy.contains(&Side::Recto(9)), roomy.contains(&Side::Loose));
    let keys: HashSet<Side> = tally(&[Side::Recto(1), Side::Verso(1), Side::Loose]).keys().copied().collect();
    println!("{} {}", keys.len(), keys.contains(&Side::Verso(1)));
    let mut fresh: HashSet<Side> = HashSet::default();
    fresh.extend(vec![Side::Recto(3), Side::Verso(3), Side::Verso(4)]);
    println!("{}", fresh.len());
}

fn made_of_those() {
    let mut pairs = HashSet::new();
    pairs.insert((Shelfmark::of("Royal.12"), Side::Recto(2)));
    println!("{} {}", pairs.contains(&(Shelfmark::of("ROYAL.12"), Side::Verso(2))),
             pairs.contains(&(Shelfmark::of("ROYAL.12"), Side::Verso(3))));

    let mut runs: HashSet<Vec<Side>> = HashSet::new();
    runs.insert(vec![Side::Recto(1), Side::Verso(2)]);
    println!("{} {}", runs.contains(&vec![Side::Verso(1), Side::Recto(2)]), runs.contains(&vec![Side::Verso(1)]));
    println!("{}", runs.contains(&[Side::Verso(1), Side::Verso(2)][..]));

    let mut spreads: HashSet<[Side; 2]> = HashSet::new();
    spreads.insert([Side::Verso(1), Side::Recto(2)]);
    println!("{}", spreads.contains(&[Side::Recto(1), Side::Verso(2)]));

    let mut perhaps: HashMap<Option<Shelfmark>, u8> = HashMap::new();
    perhaps.insert(Some(Shelfmark::of("Add.5")), 1);
    perhaps.insert(None, 2);
    println!("{:?} {:?} {:?}", perhaps.get(&Some(Shelfmark::of("ADD.5"))), perhaps.get(&None),
             perhaps.get(&Some(Shelfmark::of("Add.6"))));

    let mut either: HashMap<Result<Side, Shelfmark>, u8> = HashMap::new();
    either.insert(Ok(Side::Recto(7)), 1);
    either.insert(Err(Shelfmark::of("Lost.1")), 2);
    println!("{:?} {:?}", either.get(&Ok(Side::Verso(7))), either.get(&Err(Shelfmark::of("LOST.1"))));

    let mut boxed: HashSet<Box<Shelfmark>> = HashSet::new();
    boxed.insert(Box::new(Shelfmark::of("Add.5")));
    println!("{}", boxed.contains(&Box::new(Shelfmark::of("ADD.5"))));

    let mut counted: HashMap<Rc<Shelfmark>, u8> = HashMap::new();
    let first = Rc::new(Shelfmark::of("Add.5"));
    counted.insert(Rc::clone(&first), 1);
    println!("{:?} {}", counted.get(&Rc::new(Shelfmark::of("add.5"))), Rc::strong_count(&first));

    let here = Shelfmark::of("Stowe.9");
    let there = Shelfmark::of("STOWE.9");
    let mut lent: HashMap<&Shelfmark, u8> = HashMap::new();
    lent.insert(&here, 5);
    println!("{:?} {}", lent.get(&there), lent.len());

    let mut cited = HashMap::new();
    cited.insert(Citation { mark: Shelfmark::of("Royal.12"), side: Side::Recto(3), line: 4 }, "glossed");
    println!("{:?}", cited.get(&Citation { mark: Shelfmark::of("ROYAL.12"), side: Side::Verso(3), line: 4 }));
    println!("{:?}", cited.get(&Citation { mark: Shelfmark::of("ROYAL.12"), side: Side::Verso(3), line: 5 }));

    let hands: HashSet<Hand> =
        [Hand::Scribe, Hand::Corrector(1), Hand::Corrector(1), Hand::Later { century: 15 }, Hand::Scribe]
            .into_iter()
            .collect();
    println!("{} {} {}", hands.len(), hands.contains(&Hand::Later { century: 15 }),
             hands.contains(&Hand::Corrector(2)));

    let mut inks: HashMap<Ink, u8> = HashMap::new();
    for ink in [Ink::Iron, Ink::Red, Ink::Iron, Ink::Carbon, Ink::Iron] {
        *inks.entry(ink).or_default() += 1;
    }
    println!("{:?} {:?} {:?}", inks[&Ink::Iron], inks[&Ink::Red], inks.get(&Ink::Carbon));

    let mut shelves: HashMap<Shelfmark, HashSet<Side>> = HashMap::new();
    shelves.entry(Shelfmark::of("Royal.12")).or_default().insert(Side::Recto(1));
    shelves.entry(Shelfmark::of("ROYAL.12")).or_default().insert(Side::Verso(1));
    shelves.entry(Shelfmark::of("royal.12")).or_insert_with(HashSet::new).insert(Side::Verso(2));
    println!("{} {}", shelves.len(), shelves[&Shelfmark::of("Royal.12")].len());

    let mut rooms: HashMap<u8, HashMap<Shelfmark, u8>> = HashMap::new();
    rooms.entry(1).or_default().insert(Shelfmark::of("Add.5"), 1);
    rooms.entry(1).or_default().insert(Shelfmark::of("ADD.5"), 2);
    println!("{} {:?}", rooms[&1].len(), rooms[&1].get(&Shelfmark::of("add.5")));

    let mut stacked = vec![HashSet::new(); 2];
    stacked[1].insert(Shelfmark::of("Add.5"));
    println!("{} {}", stacked[1].contains(&Shelfmark::of("ADD.5")), stacked[0].len());
}

fn of_bare_variants() {
    let mut scripts = HashSet::new();
    println!("{} {} {}", scripts.insert(Script::Uncial), scripts.insert(Script::HalfUncial),
             scripts.insert(Script::Rotunda));
    println!("{} {} {}", scripts.len(), scripts.contains(&Script::Textura), scripts.contains(&Script::Cursive));
    println!("{:?} {:?}", scripts.get(&Script::HalfUncial).copied(), scripts.replace(Script::Textura));

    let mut leaves: HashMap<Script, Vec<u16>> = HashMap::new();
    for (script, leaf) in [(Script::Uncial, 1), (Script::Cursive, 2), (Script::HalfUncial, 3), (Script::Rotunda, 4)] {
        leaves.entry(script).or_default().push(leaf);
    }
    println!("{} {:?} {:?}", leaves.len(), leaves.get(&Script::HalfUncial), leaves.get(&Script::Textura));

    let by_script = tally(&[Script::Textura, Script::Rotunda, Script::Uncial, Script::Textura]);
    println!("{} {:?} {:?}", by_script.len(), by_script.get(&Script::Rotunda), by_script.get(&Script::Cursive));

    let mut dated: HashMap<(Script, u8), &str> = HashMap::new();
    dated.insert((Script::Uncial, 8), "early");
    println!("{:?} {:?}", dated.get(&(Script::HalfUncial, 8)), dated.get(&(Script::HalfUncial, 9)));
    let both: HashSet<Option<Script>> = [Some(Script::Textura), None, Some(Script::Rotunda)].into_iter().collect();
    println!("{} {}", both.len(), both.contains(&Some(Script::Rotunda)));
    let copied = scripts.clone();
    println!("{} {}", copied.contains(&Script::HalfUncial), &copied | &HashSet::from([Script::Cursive]) == copied);
    let joined = &copied | &HashSet::from([Script::Cursive, Script::Rotunda]);
    println!("{} {}", joined.len(), joined.contains(&Script::Textura));
}

fn kept_elsewhere() {
    let mut catalogue = Catalogue::default();
    catalogue.lines.insert(Shelfmark::of("Royal.12"), 30);
    catalogue.seen.insert(Side::Recto(6));
    catalogue.by_ink.entry(Ink::Red).or_default().push(Shelfmark::of("Add.5"));
    println!("{:?} {} {:?}", catalogue.lines.get(&Shelfmark::of("ROYAL.12")), catalogue.seen.contains(&Side::Verso(6)),
             catalogue.by_ink.get(&Ink::Red).map(|marks| marks.len()));

    let mut index = Index::new();
    index.note("Royal.12", 3);
    index.note("ROYAL.12", 9);
    index.note("Add.5", 1);
    println!("{} {:?}", index.places.len(), index.places.get(&Shelfmark::of("royal.12")));

    {
        let mut lent = LENT.lock().unwrap();
        let set = lent.get_or_insert_with(HashSet::new);
        set.insert(Shelfmark::of("Royal.12"));
        set.insert(Shelfmark::of("ROYAL.12"));
        println!("{} {}", set.len(), set.contains(&Shelfmark::of("royal.12")));
    }
    println!("{:?} {:?}", PRICED.get(&Shelfmark::of("COTTON.NERO")), PRICED.get(&Shelfmark::of("cotton.otho")));
    TURNED.with(|turned| {
        *turned.borrow_mut().entry(Side::Recto(2)).or_insert(0) += 1;
        *turned.borrow_mut().entry(Side::Verso(2)).or_insert(0) += 1;
        println!("{} {:?}", turned.borrow().len(), turned.borrow().get(&Side::Recto(2)));
    });

    let by_mark = tally(&[Shelfmark::of("Add.5"), Shelfmark::of("ADD.5"), Shelfmark::of("Stowe.9")]);
    println!("{} {:?}", by_mark.len(), by_mark.get(&Shelfmark::of("add.5")));
    let by_side = tally(&[Side::Recto(1), Side::Verso(1), Side::Loose, Side::Loose, Side::Verso(2)]);
    println!("{} {:?} {:?}", by_side.len(), by_side.get(&Side::Verso(1)), by_side.get(&Side::Loose));
    let by_word = tally(&[String::from("Add.5"), String::from("ADD.5")]);
    println!("{} {:?}", by_word.len(), by_word.get("ADD.5"));
    let by_pair = tally(&[(Ink::Red, 1u8), (Ink::Red, 1), (Ink::Iron, 1)]);
    println!("{} {:?}", by_pair.len(), by_pair.get(&(Ink::Red, 1)));
}

fn main() {
    a_map();
    a_set();
    made_of_those();
    of_bare_variants();
    kept_elsewhere();
}
