// `Borrow`: a function that takes whatever can be borrowed as a `Chart`
// takes a `Chart`, a `&Chart` or a `Box<Chart>`, and one that asks for a
// `str` or a slice takes what owns one as well.
use std::borrow::Borrow;

#[derive(Debug, PartialEq)]
struct Chart {
    name: String,
    sheets: Vec<u32>,
}

impl Chart {
    fn of(name: &str, sheets: &[u32]) -> Chart {
        Chart { name: name.to_string(), sheets: sheets.to_vec() }
    }

    /// Has this chart more sheets than the other, however the other is handed over?
    fn outnumbers<C>(&self, other: C) -> bool
    where
        C: Borrow<Chart>,
    {
        self.sheets.len() > other.borrow().sheets.len()
    }
}

/// A type of the program's can say what it lends.
struct Hail(String);

impl Borrow<str> for Hail {
    fn borrow(&self) -> &str {
        &self.0
    }
}

fn sheets_in<C: Borrow<Chart>>(charts: &[C]) -> usize {
    charts.iter().map(|chart| chart.borrow().sheets.len()).sum()
}

fn longest<S: Borrow<str>>(names: &[S]) -> usize {
    names.iter().map(|name| name.borrow().len()).max().unwrap_or(0)
}

fn total<V>(soundings: V) -> u32
where
    V: Borrow<[u32]>,
{
    soundings.borrow().iter().sum()
}

/// What is kept under a key is asked for with whatever the key lends: a
/// `&str` where the keys are Strings.
struct Lockers<K, V> {
    kept: Vec<(K, V)>,
}

impl<K, V> Lockers<K, V> {
    fn get<Q>(&self, key: &Q) -> Option<&V>
    where
        K: Borrow<Q>,
        Q: PartialEq + ?Sized,
    {
        self.kept.iter().find(|(mine, _)| mine.borrow() == key).map(|(_, value)| value)
    }
}

fn holds<K: Borrow<Q>, Q: PartialEq + ?Sized>(keys: &[K], wanted: &Q) -> bool {
    keys.iter().any(|key| key.borrow() == wanted)
}

fn main() {
    let channel = Chart::of("The Channel", &[2675, 2656, 2649]);
    let downs = Chart::of("The Downs", &[1828]);

    println!("{} {}", channel.outnumbers(&downs), downs.outnumbers(&channel));
    println!("{}", channel.outnumbers(Box::new(Chart::of("Scilly", &[34, 883, 1148, 2565]))));
    println!("{}", sheets_in(&[&channel, &downs, &channel]));
    println!("{}", channel.outnumbers(downs));
    println!("{}", sheets_in(&vec![channel]));

    println!("{}", longest(&["lee", "weather"]));
    println!("{}", longest(&[String::from("abeam"), String::from("astern")]));
    println!("{}", longest(&[Hail(String::from("ahoy there")), Hail(String::from("ahoy"))]));
    println!("{}", total(vec![3, 4, 5]));
    println!("{}", total([1u32, 2]));
    println!("{}", total(&[7u32, 8][..]));

    // with no bound to say what is borrowed, the type that is wanted says
    let depth = String::from("fathom");
    let text: &str = depth.borrow();
    let whole: &String = depth.borrow();
    println!("{} {}", text.len(), whole.capacity() >= 6);
    let marks = vec![2u8, 3, 5];
    let slice: &[u8] = marks.borrow();
    println!("{:?}", slice);
    let fathoms = 5u32;
    let same: &u32 = fathoms.borrow();
    println!("{same}");

    // what a key lends is what is asked with
    let lockers = Lockers { kept: vec![("flags".to_string(), 26), ("lamps".to_string(), 4)] };
    println!("{:?} {:?}", lockers.get("lamps"), lockers.get(&"flags".to_string()));
    let numbered = Lockers { kept: vec![(10u16, 'a'), (20, 'b')] };
    println!("{:?} {:?}", numbered.get(&20), numbered.get(&30));
    println!("{} {}", holds(&["jib".to_string()], "jib"), holds(&[1, 2, 3], &4));
    println!("{}", holds(&[vec![1u8], vec![2, 3]], &[2u8, 3][..]));
    println!("{} {}", holds(&[Box::new(7)], &7), holds(&[std::rc::Rc::new('x')], &'x'));
}
