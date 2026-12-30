// What a program says is equal for a type of its own is what `==` means for
// that type wherever the library compares two of its values, and inside
// whatever holds them.

use std::collections::{BTreeMap, HashMap, VecDeque};
use std::rc::Rc;

// A light is the same light whatever the weather shows of it: the two that
// are lit are equal, and so are the two that are not.
#[derive(Debug, Clone, Copy)]
enum Light {
    Bright,
    Dim,
    Hidden,
    Out,
}

impl Light {
    fn lit(self) -> bool {
        matches!(self, Light::Bright | Light::Dim)
    }
}

impl PartialEq for Light {
    fn eq(&self, other: &Self) -> bool {
        self.lit() == other.lit()
    }
}

// A name is the same name in capitals.
#[derive(Debug, Clone)]
struct Hail(String);

impl PartialEq for Hail {
    fn eq(&self, other: &Hail) -> bool {
        self.0.eq_ignore_ascii_case(&other.0)
    }
}

// and it can be compared with plain text
impl PartialEq<str> for Hail {
    fn eq(&self, other: &str) -> bool {
        self.0.eq_ignore_ascii_case(other)
    }
}

// One that holds them, and derives what is equal from them.
#[derive(Debug, Clone, PartialEq)]
struct Signal {
    light: Light,
    hail: Hail,
    count: u8,
}

#[derive(Debug, Clone, PartialEq)]
enum Sighting {
    Nothing,
    Shown(Light),
    Called { hail: Hail, times: u8 },
}

fn hail(text: &str) -> Hail {
    Hail(text.to_string())
}

fn main() {
    // by the operators
    println!("{} {}", Light::Bright == Light::Dim, Light::Bright != Light::Dim);
    println!("{} {}", Light::Dim == Light::Hidden, Light::Out != Light::Hidden);
    println!("{} {}", hail("ahoy") == hail("AHOY"), hail("ahoy") != hail("avast"));
    println!("{} {}", hail("Ahoy") == *"ahoy", hail("Ahoy") != *"ahoy");
    println!("{} {}", Light::Bright.eq(&Light::Dim), Light::Bright.ne(&Light::Dim));

    // inside what the library has
    println!("{}", Some(Light::Bright) == Some(Light::Dim));
    println!("{}", Some(Light::Bright) == None);
    println!("{}", Some(hail("ahoy")) != Some(hail("Ahoy")));
    println!("{}", Ok::<Light, u8>(Light::Out) == Ok(Light::Hidden));
    println!("{}", Err::<u8, Hail>(hail("x")) == Err(hail("X")));
    println!("{}", (Light::Dim, 1) == (Light::Bright, 1));
    println!("{}", (Light::Dim, hail("a"), 2) == (Light::Bright, hail("A"), 3));
    println!("{}", [Light::Dim, Light::Out] == [Light::Bright, Light::Hidden]);
    println!("{}", vec![Light::Dim, Light::Out] == vec![Light::Bright, Light::Hidden]);
    println!("{}", vec![Light::Dim, Light::Out] == [Light::Bright, Light::Bright]);
    println!("{}", vec![hail("a"), hail("b")] != vec![hail("A"), hail("B")]);
    println!("{}", vec![vec![Light::Dim]] == vec![vec![Light::Bright]]);
    println!("{}", &vec![Light::Dim][..] == &[Light::Bright][..]);
    println!("{}", Box::new(Light::Dim) == Box::new(Light::Bright));
    println!("{}", Rc::new(hail("lee")) == Rc::new(hail("LEE")));
    println!("{}", &Light::Dim == &Light::Bright);
    println!("{}", vec![Some((Light::Dim, hail("a")))] == vec![Some((Light::Bright, hail("A")))]);
    let seen: VecDeque<Light> = [Light::Dim, Light::Out].into_iter().collect();
    let shown: VecDeque<Light> = [Light::Bright, Light::Hidden].into_iter().collect();
    println!("{}", seen == shown);

    // by the library's methods
    let lights = vec![Light::Hidden, Light::Out, Light::Dim, Light::Bright, Light::Out];
    println!("{} {}", lights.contains(&Light::Bright), lights[..2].contains(&Light::Bright));
    let mut run = lights.clone();
    run.dedup();
    println!("{:?}", run);
    println!("{}", lights.iter().eq([Light::Out, Light::Out, Light::Bright, Light::Dim, Light::Hidden].iter()));
    println!("{}", lights.iter().ne(run.iter()));
    println!("{:?}", lights.iter().position(|light| *light == Light::Bright));
    let hails = vec![hail("Ahoy"), hail("AHOY"), hail("avast"), hail("ahoy")];
    println!("{}", hails.contains(&hail("AVAST")));
    let mut once = hails.clone();
    once.dedup();
    println!("{:?}", once);
    println!("{}", hails.iter().filter(|h| **h == hail("ahoy")).count());
    println!("{}", hails.iter().any(|h| h == "AVAST"));
    assert_eq!(Light::Hidden, Light::Out);
    assert_ne!(Light::Hidden, Light::Dim);
    assert_eq!(vec![hail("a")], vec![hail("A")]);
    assert_eq!(hails.first(), Some(&hail("AHOY")));
    assert_eq!(once.last().cloned(), Some(hail("AHOY")));

    // in maps, where the values are compared
    let mut berths = HashMap::new();
    berths.insert(1, Light::Dim);
    berths.insert(2, Light::Out);
    let mut others = HashMap::new();
    others.insert(2, Light::Hidden);
    others.insert(1, Light::Bright);
    println!("{}", berths == others);
    others.insert(2, Light::Bright);
    println!("{}", berths == others);
    let sorted: BTreeMap<u8, Hail> = [(1, hail("a")), (2, hail("b"))].into_iter().collect();
    let shouted: BTreeMap<u8, Hail> = [(1, hail("A")), (2, hail("B"))].into_iter().collect();
    println!("{}", sorted == shouted);

    // and in what derives from them
    let one = Signal { light: Light::Dim, hail: hail("ahoy"), count: 2 };
    let two = Signal { light: Light::Bright, hail: hail("AHOY"), count: 2 };
    let three = Signal { light: Light::Out, hail: hail("AHOY"), count: 2 };
    println!("{} {} {}", one == two, one == three, one != three);
    println!("{}", vec![one.clone(), three.clone()] == vec![two.clone(), three.clone()]);
    println!("{}", Sighting::Shown(Light::Dim) == Sighting::Shown(Light::Bright));
    println!("{}", Sighting::Shown(Light::Dim) == Sighting::Shown(Light::Out));
    println!("{}", Sighting::Shown(Light::Out) == Sighting::Nothing);
    println!("{}", Sighting::Nothing == Sighting::Nothing);
    println!(
        "{}",
        Sighting::Called { hail: hail("ho"), times: 1 } == Sighting::Called { hail: hail("HO"), times: 1 }
    );
    println!(
        "{}",
        Sighting::Called { hail: hail("ho"), times: 1 } == Sighting::Called { hail: hail("HO"), times: 2 }
    );
    println!("{}", [Sighting::Nothing, Sighting::Shown(Light::Hidden)].contains(&Sighting::Shown(Light::Out)));
}
