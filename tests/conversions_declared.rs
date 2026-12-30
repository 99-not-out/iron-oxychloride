// What is made From another thing, tried as one, and read from text: by the
// path of the type and of the trait, after a dot, handed over, and in bodies
// that know the bound alone.
use std::cell::{Cell, OnceCell, RefCell};
use std::collections::{BTreeMap, BTreeSet, BinaryHeap, HashMap, HashSet, LinkedList, VecDeque};
use std::error::Error;
use std::ffi::OsString;
use std::io;
use std::path::PathBuf;
use std::rc::Rc;
use std::str::FromStr;
use std::sync::atomic::{AtomicBool, AtomicU16};
use std::sync::{Arc, Mutex, RwLock};

#[derive(Debug, Clone, PartialEq, Default)]
struct Draught {
    feet: u32,
}

impl From<u32> for Draught {
    fn from(feet: u32) -> Self {
        Draught { feet }
    }
}

impl From<Draught> for u64 {
    fn from(draught: Draught) -> u64 {
        draught.feet as u64
    }
}

impl TryFrom<&str> for Draught {
    type Error = String;
    fn try_from(text: &str) -> Result<Self, String> {
        let feet = text.strip_suffix("ft").ok_or("no feet")?;
        feet.parse()
            .map(|feet| Draught { feet })
            .map_err(|e| format!("{text}: {e}"))
    }
}

impl FromStr for Draught {
    type Err = String;
    fn from_str(text: &str) -> Result<Self, String> {
        Draught::try_from(text)
    }
}

fn widened<T: From<u8>>(n: u8) -> (T, T) {
    (T::from(n), 7.into())
}

fn narrowed<T: TryInto<u8>>(n: T) -> Option<u8> {
    n.try_into().ok()
}

fn read<T: FromStr>(text: &str) -> Option<T> {
    T::from_str(text).ok().or(text.trim().parse().ok())
}

fn titled(name: impl Into<String>, more: impl Into<Option<u8>>) -> String {
    format!("{}{:?}", name.into(), more.into())
}

fn failing(text: &str) -> Result<i32, Box<dyn Error>> {
    if text.is_empty() {
        return Err("nothing there".into());
    }
    Ok(text.parse::<i32>()?)
}

fn main() {
    // numbers
    println!(
        "{} {} {}",
        u64::from(7u32),
        i32::from(true),
        f64::from(2.5f32)
    );
    println!(
        "{} {} {}",
        u32::from('a'),
        char::from(98),
        <u16 as From<u8>>::from(9)
    );
    let wide: i64 = (-4i32).into();
    println!("{} {:?} {:?}", wide, widened::<u32>(3), widened::<f64>(3));
    println!("{:?} {:?}", u8::try_from(300), u8::try_from(200i64));
    println!("{:?} {:?}", narrowed(12i32), narrowed(-1i64));
    println!("{:?} {:?}", char::try_from(0x41u32), u8::try_from('é'));
    println!("{:?}", [1u8, 2].map(u32::from));

    // the program's own, both ways
    let draught = Draught::from(12);
    let deep: u64 = draught.clone().into();
    println!("{:?} {} {}", draught, deep, u64::from(Draught { feet: 3 }));
    println!(
        "{:?} {:?}",
        Draught::try_from("9ft"),
        Draught::try_from("9")
    );
    let tried: Result<Draught, _> = "xft".try_into();
    println!("{:?} {:?}", tried, "4ft".parse::<Draught>());
    println!("{:?}", [1, 2].map(Draught::from));

    // text, paths and what owns them
    println!("{} {}", String::from("keel"), String::from('k'));
    println!("{:?} {:?}", PathBuf::from("a/b"), OsString::from("c"));
    println!(
        "{:?} {:?}",
        Vec::from("hull"),
        Vec::<u8>::from(String::from("ab"))
    );
    println!("{} {}", titled("rib", 3), titled(String::from("s"), None));
    let (boxed, shared): (Box<str>, Rc<str>) = ("plank".into(), Rc::from("mast"));
    println!("{} {} {}", boxed, shared, String::from(boxed.clone()));
    let row: Arc<[u8]> = vec![1, 2].into();
    println!("{:?} {:?}", row, Box::<[i32]>::from([3, 4]));

    // the collections
    println!("{:?} {:?}", Vec::from([1, 2]), Vec::from(&[3, 4][..]));
    println!(
        "{:?} {:?}",
        VecDeque::from(vec![1, 2]),
        Vec::from(VecDeque::from([5]))
    );
    println!(
        "{:?} {:?}",
        LinkedList::from(['a']),
        BinaryHeap::from([2, 9]).into_sorted_vec()
    );
    println!(
        "{:?} {:?}",
        BTreeMap::from([(2, 'b'), (1, 'a')]),
        BTreeSet::from([3, 1])
    );
    println!("{:?} {:?}", HashMap::from([("x", 1)]), HashSet::from([4]));
    println!(
        "{:?} {:?}",
        <[u8; 2]>::try_from(&[1u8, 2][..]),
        <[u8; 2]>::try_from(vec![1u8])
    );

    // what is made of the things in what is gone through
    println!(
        "{:?} {}",
        Vec::from_iter(1..4),
        String::from_iter(['o', 'k'])
    );
    println!("{:?}", BTreeMap::from_iter(["b", "a"].into_iter().zip(1..)));
    println!(
        "{:?}",
        <VecDeque<u8> as FromIterator<u8>>::from_iter([1, 2])
    );
    let all: Option<Vec<i32>> = FromIterator::from_iter([Some(1), Some(2)]);
    println!(
        "{:?} {:?}",
        all,
        Result::<Vec<u8>, String>::from_iter([Err("e".to_string())])
    );
    println!("{:?}", [vec!['a'], vec!['b', 'c']].map(String::from_iter));

    // what holds one thing
    println!(
        "{:?} {:?} {:?}",
        Rc::from(1),
        Cell::from(2),
        RefCell::from("c")
    );
    println!("{:?} {:?}", Mutex::from(3), RwLock::from('r'));
    println!(
        "{:?} {:?} {:?}",
        OnceCell::from(4),
        AtomicU16::from(5),
        AtomicBool::from(true)
    );
    println!("{:?} {:?}", Some(6).map(Rc::from), Option::from("some"));

    // errors
    println!("{:?} {}", failing("8").unwrap(), failing("").unwrap_err());
    println!(
        "{} {}",
        failing("q").unwrap_err(),
        io::Error::from(io::ErrorKind::NotFound)
    );
    let kinds: Result<(), io::Error> = Err(io::ErrorKind::Other).map_err(From::from);
    println!("{:?}", kinds.map_err(|e| e.kind()));

    // text that is read
    println!(
        "{:?} {:?} {:?}",
        read::<u8>("7"),
        read::<bool>(" true"),
        read::<f64>("x")
    );
    println!(
        "{:?} {:?}",
        i32::from_str("12"),
        char::from_str("ab").is_err()
    );
    let read: Result<u8, _> = FromStr::from_str("256");
    println!("{:?} {:?}", read, <u16 as FromStr>::from_str("256"));
}
