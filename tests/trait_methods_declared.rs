// What the traits of the library give whatever implements them, Clone, the
// comparisons, the order, ToOwned, ToString and Hash: after a dot, by the
// path of the trait and of the type, handed over, through references and
// pointers, on types with impls of their own, and in generic bodies.

use std::cmp::Ordering;
use std::collections::hash_map::DefaultHasher;
use std::collections::{BTreeMap, BTreeSet, HashMap, HashSet, VecDeque};
use std::fmt;
use std::hash::{Hash, Hasher};
use std::rc::Rc;

#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord, Hash)]
struct Berth {
    deck: u8,
    name: String,
}

#[derive(Debug)]
struct Buoy {
    depth: u32,
}
impl Clone for Buoy {
    fn clone(&self) -> Self {
        Buoy {
            depth: self.depth + 1,
        }
    }
}
impl PartialEq for Buoy {
    fn eq(&self, other: &Self) -> bool {
        self.depth % 10 == other.depth % 10
    }
}
impl Eq for Buoy {}
impl PartialOrd for Buoy {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}
impl Ord for Buoy {
    fn cmp(&self, other: &Self) -> Ordering {
        (self.depth % 10).cmp(&(other.depth % 10))
    }
}
impl fmt::Display for Buoy {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        write!(f, "<{}>", self.depth)
    }
}

struct Bare(u8);

fn hash_of<T: Hash + ?Sized>(value: &T) -> u64 {
    let mut state = DefaultHasher::new();
    value.hash(&mut state);
    state.finish()
}
fn same<T: PartialEq>(a: &T, b: &T) -> (bool, bool) {
    (a.eq(b), a.ne(b))
}
fn larger<T: Ord + Clone>(a: &T, b: &T) -> T {
    a.max(b).clone()
}
fn owned<T: ToOwned + ?Sized>(of: &T) -> T::Owned {
    of.to_owned()
}
fn text<T: ToString + ?Sized>(of: &T) -> String {
    of.to_string()
}

fn main() {
    let berth = Berth {
        deck: 2,
        name: "aft".to_string(),
    };
    let other = Berth {
        deck: 2,
        name: "bow".to_string(),
    };

    // by the path of the trait
    println!("{:?} {:?}", Clone::clone(&berth), Clone::clone(&7u8));
    println!(
        "{} {}",
        PartialEq::eq(&berth, &other),
        PartialEq::ne(&berth, &other)
    );
    println!(
        "{:?} {:?}",
        PartialOrd::partial_cmp(&1.5, &0.5),
        Ord::cmp(&berth, &other)
    );
    println!(
        "{} {}",
        PartialOrd::lt(&3, &4),
        PartialOrd::ge("lee", "luff")
    );
    println!(
        "{} {} {}",
        Ord::max(3, 4),
        Ord::min("lee", "luff"),
        Ord::clamp(9, 1, 5)
    );
    println!(
        "{} {}",
        ToString::to_string(&4.5),
        ToString::to_string("lee")
    );
    println!(
        "{:?} {:?}",
        ToOwned::to_owned("lee"),
        ToOwned::to_owned(&[1, 2][..])
    );
    println!("{:?}", <Berth as Clone>::clone(&berth));
    println!(
        "{:?} {:?}",
        <str as ToOwned>::to_owned("hull"),
        <[u8] as ToOwned>::to_owned(&[1, 2])
    );
    println!(
        "{} {}",
        <u8 as Ord>::max(3, 9),
        <String as PartialEq<str>>::eq(&berth.name, "aft")
    );

    // handed over
    let names = ["mast", "boom", "spar"];
    let kept: Vec<String> = names.iter().map(ToString::to_string).collect();
    let more: Vec<String> = kept.iter().map(Clone::clone).collect();
    let again: Vec<String> = kept.iter().map(String::clone).collect();
    let plain: Vec<String> = names.iter().copied().map(ToOwned::to_owned).collect();
    println!("{:?} {:?} {:?} {:?}", kept, more, again, plain);
    println!(
        "{:?} {:?}",
        [3, 9, 4].into_iter().reduce(Ord::max),
        [3, 9, 4].into_iter().reduce(Ord::min)
    );
    let mut sorted = vec![3, 1, 2];
    sorted.sort_by(Ord::cmp);
    println!("{:?}", sorted);
    let mut floats = vec![2.5, 0.5];
    floats.sort_by(|a, b| b.partial_cmp(a).unwrap());
    println!("{:?}", floats);

    // through references, boxes and counted pointers
    let lent = &&berth;
    println!(
        "{:?} {} {}",
        lent.clone(),
        lent.eq(&&other),
        lent.cmp(&&other) == Ordering::Less
    );
    let boxed = Box::new(berth.clone());
    println!(
        "{:?} {} {:?}",
        boxed.clone(),
        boxed.eq(&Box::new(other.clone())),
        boxed.cmp(&Box::new(other.clone()))
    );
    let shared = Rc::new(String::from("keel"));
    println!(
        "{} {} {}",
        shared.clone(),
        shared.to_string(),
        shared.eq(&Rc::new("keel".to_string()))
    );
    println!(
        "{} {}",
        Rc::strong_count(&shared),
        shared.max(Rc::new("rudder".to_string()))
    );
    let bare = Bare(4);
    let copied: &Bare = (&bare).clone();
    let twice: &Bare = (&&bare).to_owned();
    println!("{} {}", copied.0, twice.0);

    // of what a program writes an impl for: what the trait provides
    let buoys = (Buoy { depth: 13 }, Buoy { depth: 21 });
    println!(
        "{} {} {}",
        buoys.0.ne(&buoys.1),
        buoys.0.lt(&buoys.1),
        buoys.0.ge(&buoys.1)
    );
    println!("{} {}", buoys.0.to_string(), text(&buoys.1));
    println!(
        "{:?} {:?}",
        buoys.0.clone().max(buoys.1.clone()),
        (&buoys.0).min(&buoys.1)
    );
    println!(
        "{:?}",
        buoys.0.clone().clamp(Buoy { depth: 0 }, Buoy { depth: 2 })
    );

    // in a body that is generic
    println!(
        "{:?} {:?} {:?}",
        same(&berth, &other),
        same(&2.5, &2.5),
        same(&"a", &"b")
    );
    println!(
        "{:?} {} {:?}",
        larger(&berth, &other),
        larger(&"lee", &"luff"),
        larger(&buoys.0, &buoys.1)
    );
    println!(
        "{:?} {:?} {:?}",
        owned("lee"),
        owned(&[1u8, 2][..]),
        owned(&3)
    );
    println!("{} {} {}", text("lee"), text(&'x'), text(&2.0));
    println!("{}", hash_of(&berth) == hash_of(&berth.clone()));
    println!(
        "{} {}",
        hash_of("lee") == hash_of(&"lee".to_string()),
        hash_of(&(1, 'a')) == hash_of(&(1, 'b'))
    );

    // the collections
    let rows = vec![vec![1, 2], vec![3]];
    println!(
        "{:?} {} {:?}",
        rows.clone(),
        rows.eq(&[vec![1, 2], vec![3]]),
        rows.cmp(&vec![vec![1, 3]])
    );
    println!("{:?} {:?}", rows[0].to_owned(), rows[0][1..].to_owned());
    println!("{:?} {}", Some(3).cmp(&None), Some(3).max(Some(5)).unwrap());
    println!(
        "{:?} {}",
        (1, "a").partial_cmp(&(1, "b")),
        (1, 2.5).lt(&(1, 3.5))
    );
    let map: BTreeMap<u8, &str> = [(1, "a"), (2, "b")].into_iter().collect();
    let set: BTreeSet<u8> = map.keys().cloned().collect();
    println!(
        "{:?} {:?} {}",
        map.clone(),
        set.clone(),
        map.eq(&map.clone())
    );
    let table: HashMap<u8, u8> = HashMap::from([(1, 2)]);
    let bag: HashSet<u8> = HashSet::from([4]);
    println!(
        "{:?} {} {:?} {}",
        table.clone(),
        table.eq(&table.clone()),
        bag.clone(),
        bag.ne(&bag.clone())
    );
    let queue: VecDeque<u8> = VecDeque::from([1, 2]);
    println!(
        "{:?} {} {}",
        queue.clone(),
        queue.eq(&[1, 2]),
        queue.lt(&VecDeque::from([1, 3]))
    );
    let mut kept = String::from("old");
    kept.clone_from(&"new".to_string());
    let mut row = vec![1, 2, 3];
    row.clone_from(&vec![4]);
    println!("{} {:?}", kept, row);
    println!("{} {}", 'a'.max('b'), true.min(false));
    println!(
        "{} {} {}",
        2.5f64.max(1.0),
        2.5f64.clamp(0.0, 1.0),
        (-0.0f64).eq(&0.0)
    );
}
