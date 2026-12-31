// A program's own `Hasher`, and maps and sets that hash with the hasher that
// their type names.
use std::collections::hash_map::{Entry, RandomState};
use std::collections::{BTreeMap, HashMap, HashSet, LinkedList, VecDeque};
use std::fmt::Debug;
use std::hash::{BuildHasher, BuildHasherDefault, DefaultHasher, Hash, Hasher};
use std::rc::Rc;

// one that keeps to what it has to have: all that it is fed comes to `write`
#[derive(Default, Clone)]
struct Tape {
    fed: Vec<Vec<u8>>,
}

impl Hasher for Tape {
    fn finish(&self) -> u64 {
        self.fed.iter().map(|bytes| bytes.len() as u64).sum()
    }
    fn write(&mut self, bytes: &[u8]) {
        self.fed.push(bytes.to_vec());
    }
}

fn fed<T: Hash + ?Sized>(value: &T) -> String {
    let mut tape = Tape::default();
    value.hash(&mut tape);
    format!("{:?} {}", tape.fed, tape.finish())
}

// one that has a way of its own with some numbers
#[derive(Default)]
struct Notes {
    said: Vec<String>,
}

impl Hasher for Notes {
    fn finish(&self) -> u64 {
        self.said.len() as u64
    }
    fn write(&mut self, bytes: &[u8]) {
        self.said.push(format!("bytes {bytes:?}"));
    }
    fn write_u8(&mut self, n: u8) {
        self.said.push(format!("u8 {n}"));
    }
    fn write_u32(&mut self, n: u32) {
        self.said.push(format!("u32 {n}"));
    }
    fn write_i64(&mut self, n: i64) {
        self.said.push(format!("i64 {n}"));
    }
    fn write_usize(&mut self, n: usize) {
        self.said.push(format!("usize {n}"));
    }
}

fn noted<T: Hash>(value: T) -> String {
    let mut notes = Notes::default();
    value.hash(&mut notes);
    notes.said.join(", ")
}

// a sum of all the bytes, turned at each: simple, and the same in any run
#[derive(Clone, Copy, Debug)]
struct Turning {
    sum: u64,
}

impl Default for Turning {
    fn default() -> Self {
        Turning { sum: 7 }
    }
}

impl Hasher for Turning {
    #[inline]
    fn finish(&self) -> u64 {
        self.sum
    }
    fn write(&mut self, bytes: &[u8]) {
        for &byte in bytes {
            self.sum = self.sum.rotate_left(5) ^ u64::from(byte);
            self.sum = self.sum.wrapping_mul(0x100_0000_01b3);
        }
    }
}

type Turned = BuildHasherDefault<Turning>;
type TurnedMap<K, V> = HashMap<K, V, Turned>;
type TurnedSet<T> = HashSet<T, Turned>;

// one that builds hashers that begin somewhere, and counts them
#[derive(Clone)]
struct From1 {
    start: u64,
    built: Rc<std::cell::Cell<u32>>,
}

impl BuildHasher for From1 {
    type Hasher = Turning;
    fn build_hasher(&self) -> Turning {
        self.built.set(self.built.get() + 1);
        Turning { sum: self.start }
    }
}

#[derive(Hash, PartialEq, Eq, Clone, Debug)]
enum Berth {
    Quay(u16),
    Buoy { name: String, deep: bool },
    None,
}

#[derive(Hash, PartialEq, Eq, Debug)]
#[repr(u8)]
enum Flag {
    Up = 3,
    Down = 9,
}

#[derive(Debug, Clone, Eq)]
struct Sign(String);

impl PartialEq for Sign {
    fn eq(&self, other: &Sign) -> bool {
        self.0.eq_ignore_ascii_case(&other.0)
    }
}

impl Hash for Sign {
    fn hash<H: Hasher>(&self, state: &mut H) {
        for c in self.0.chars() {
            c.to_ascii_lowercase().hash(state);
        }
        state.write_u8(1);
    }
}

// passes on what it is fed, and how often
struct Passing<H> {
    inner: H,
    times: usize,
}

impl<H: Hasher> Hasher for Passing<H> {
    fn finish(&self) -> u64 {
        self.inner.finish()
    }
    fn write(&mut self, bytes: &[u8]) {
        self.times += 1;
        self.inner.write(bytes);
    }
}

fn feed(state: &mut dyn Hasher) {
    state.write_u16(0x0102);
    state.write(b"xy");
    state.write_i8(-1);
}

// in generic code: whatever the hasher
fn tally<S: BuildHasher>(words: &[&str], mut into: HashMap<String, u32, S>) -> Vec<(String, u32)> {
    for word in words {
        *into.entry(word.to_string()).or_insert(0) += 1;
    }
    let mut all: Vec<_> = into.into_iter().collect();
    all.sort();
    all
}

struct Index<K, S = RandomState> {
    at: HashMap<K, usize, S>,
    order: Vec<K>,
}

impl<K: Hash + Eq + Clone> Index<K> {
    fn new() -> Self {
        Index::with_hasher(RandomState::new())
    }
}

impl<K: Hash + Eq + Clone, S: BuildHasher> Index<K, S> {
    fn with_hasher(hasher: S) -> Self {
        Index {
            at: HashMap::with_hasher(hasher),
            order: Vec::new(),
        }
    }
    fn place(&mut self, key: K) -> usize {
        let next = self.order.len();
        match self.at.entry(key) {
            Entry::Occupied(there) => *there.get(),
            Entry::Vacant(free) => {
                self.order.push(free.key().clone());
                *free.insert(next)
            }
        }
    }
}

fn sorted<T: Ord + Clone + Debug, S>(set: &HashSet<T, S>) -> Vec<T> {
    let mut all: Vec<T> = set.iter().cloned().collect();
    all.sort();
    all
}

fn main() {
    // what each type feeds
    println!("{}", fed(&7u8));
    println!("{}", fed(&-2i16));
    println!("{}", fed(&0x01020304u32));
    println!("{}", fed(&u128::MAX));
    println!("{}", fed(&true));
    println!("{}", fed(&'é'));
    println!("{}", fed("été"));
    println!("{}", fed(&String::from("ab")));
    println!("{}", fed(&()));
    println!("{}", fed(&(1u8, 'x', "y")));
    println!("{}", fed(&[1u8, 2, 3]));
    println!("{}", fed(&vec![1u16, 2]));
    println!("{}", fed(&[-1i32, 5][..]));
    println!("{}", fed(&vec!["a", "b"]));
    println!("{}", fed(&vec![true, false]));
    println!("{}", fed(&Some(3u8)));
    println!("{}", fed(&None::<u8>));
    println!("{}", fed(&Ok::<u8, u8>(3)));
    println!("{}", fed(&VecDeque::from([1u8, 2])));
    println!("{}", fed(&LinkedList::from([1u8])));
    println!("{}", fed(&BTreeMap::from([(1u8, 2u8)])));
    println!("{}", fed(&Box::new(Rc::new(5u8))));
    println!("{}", fed(&std::cmp::Ordering::Less));
    println!("{}", fed(&std::time::Duration::from_millis(1500)));
    println!("{}", fed(&Berth::Quay(4)));
    let name = String::from("n");
    println!("{}", fed(&Berth::Buoy { name, deep: true }));
    println!("{} {}", fed(&Berth::None), fed(&Flag::Down));
    println!("{}", fed(&Sign("Hi".into())));

    println!("{}", noted((3u32, -4i64, 5u16, 6i32)));
    println!("{}", noted("ab"));
    println!("{}", noted(vec![Berth::Quay(1), Berth::None]));
    println!("{}", noted([1i8, -1]));

    // passed on, and through a `dyn Hasher`
    let mut passing = Passing {
        inner: DefaultHasher::new(),
        times: 0,
    };
    (1u32, "two").hash(&mut passing);
    let mut plain = DefaultHasher::new();
    (1u32, "two").hash(&mut plain);
    println!("{} {}", passing.times, passing.finish() == plain.finish());
    let mut tape = Tape::default();
    feed(&mut tape);
    println!("{:?}", tape.fed);
    let mut boxed: Box<dyn Hasher> = Box::new(Turning::default());
    boxed.write_u64(12);
    5u8.hash(&mut boxed);
    println!("{}", boxed.finish());

    // maps
    let mut stock: TurnedMap<&str, i32> = TurnedMap::default();
    stock.insert("rope", 3);
    stock.insert("sail", 1);
    println!("{:?} {:?}", stock.insert("rope", 5), stock.get("rope"));
    println!("{} {}", stock["sail"], stock.contains_key("mast"));
    *stock.get_mut("sail").unwrap() += 1;
    stock.extend([("mast", 1), ("sail", 9)]);
    println!("{:?} {}", stock.remove("sail"), stock.len());
    let copy = stock.clone();
    println!("{}", copy == stock);
    let made: TurnedMap<String, usize> = ["a", "bb"]
        .iter()
        .map(|s| (s.to_string(), s.len()))
        .collect();
    println!("{:?} {:?}", made.get("bb"), made.get("c"));
    println!(
        "{}",
        made.hasher().hash_one("a") == Turned::default().hash_one("a")
    );

    // by a builder that is a value
    let built = Rc::new(std::cell::Cell::new(0));
    let from = From1 {
        start: 11,
        built: Rc::clone(&built),
    };
    println!("{}", from.hash_one(3u8));
    let mut berths = HashMap::with_capacity_and_hasher(4, from.clone());
    berths.insert(Berth::Quay(2), "tug");
    berths.insert(Berth::None, "adrift");
    println!(
        "{:?} {:?}",
        berths.get(&Berth::Quay(2)),
        berths.get(&Berth::Quay(3))
    );
    println!("{} {}", berths.hasher().start, built.get() >= 5);
    let mut signs: HashSet<Sign, From1> = HashSet::with_hasher(from);
    println!(
        "{} {}",
        signs.insert(Sign("Ahoy".into())),
        signs.insert(Sign("AHOY".into()))
    );
    println!("{:?}", signs.get(&Sign("ahoy".into())));

    // sets
    let odd: TurnedSet<u32> = (1..10).step_by(2).collect();
    let mut low = TurnedSet::default();
    low.extend(1..5);
    println!("{:?} {:?}", sorted(&(&odd & &low)), sorted(&(&odd | &low)));
    let mut only: Vec<_> = low.difference(&odd).copied().collect();
    only.sort_unstable();
    println!("{only:?} {}", low.is_subset(&odd));

    // generic
    let words = ["to", "be", "or", "to"];
    println!("{:?}", tally(&words, HashMap::new()));
    println!(
        "{:?}",
        tally(&words, HashMap::with_hasher(Turned::default()))
    );
    let mut index = Index::new();
    println!(
        "{} {} {}",
        index.place('a'),
        index.place('b'),
        index.place('a')
    );
    let mut index: Index<String, Turned> = Index::with_hasher(Default::default());
    println!("{} {}", index.place("x".into()), index.place("x".into()));
    println!("{}", index.at.len());

    // the one that a map has if it names none
    let state = RandomState::new();
    let (mut one, mut two) = (state.build_hasher(), state.build_hasher());
    one.write(b"abc");
    two.write(b"abc");
    println!(
        "{} {}",
        one.finish() == two.finish(),
        state.hash_one(5) == state.hash_one(5)
    );
    println!("{state:?} {:?}", HashMap::<u8, u8>::new().hasher());
    let named: HashMap<u8, char, RandomState> = HashMap::from([(1, 'a')]);
    let plain: HashMap<u8, char> = named;
    println!("{plain:?}");

    // a row of a type that has a `hash_slice` of its own
    let holds = [Hold(3), Hold(4)];
    println!("{} {}", fed(&holds), fed(&holds[..1]));
    println!("{}", fed(&Vec::from(holds)));
    println!("{}", fed(&LinkedList::from([Hold(3), Hold(4)])));

    // a hasher that hands on what it is fed to another
    let mut stores = HashMap::from([(Caseless("Tar".into()), 1)]);
    *stores.entry(Caseless("TAR".into())).or_insert(0) += 1;
    println!("{:?} {}", stores.get(&Caseless("tar".into())), stores.len());
    println!("{}", fed(&Caseless("Tar".into())));

    // a map that nothing can be put in, since it has no hasher
    let idle: HashMap<u8, u8, Idle> = HashMap::with_hasher(Idle);
    println!("{idle:?} {:?} {:?}", idle.hasher(), idle.clone().len());
    println!("{:?}", BuildHasherDefault::<Turning>::default());
}

struct Hold(u8);

impl Hash for Hold {
    fn hash<H: Hasher>(&self, state: &mut H) {
        state.write_u8(self.0);
    }
    fn hash_slice<H: Hasher>(holds: &[Hold], state: &mut H) {
        state.write(&holds.iter().map(|hold| hold.0 * 2).collect::<Vec<u8>>());
    }
}

struct Lowered<'a, H>(&'a mut H);

impl<H: Hasher> Hasher for Lowered<'_, H> {
    fn finish(&self) -> u64 {
        self.0.finish()
    }
    fn write(&mut self, bytes: &[u8]) {
        self.0.write(&bytes.to_ascii_lowercase());
    }
}

struct Caseless(String);

impl Hash for Caseless {
    fn hash<H: Hasher>(&self, state: &mut H) {
        self.0.hash(&mut Lowered(state));
    }
}

impl PartialEq for Caseless {
    fn eq(&self, other: &Caseless) -> bool {
        self.0.eq_ignore_ascii_case(&other.0)
    }
}

impl Eq for Caseless {}

#[derive(Debug, Clone)]
struct Idle;
