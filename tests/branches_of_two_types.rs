// edition:2024
// Where several expressions come to one type, whichever of them is given up
// for the other: a `&String` for a `&str`, whether it is first or last.
use std::fmt::Debug;
use std::rc::Rc;

fn or_else<'a>(name: Option<&'a String>, spare: &'a str) -> usize {
    let first = if let Some(name) = name { name } else { spare };
    let last = if name.is_none() { spare } else { name.unwrap() };
    let arm = match name {
        Some(name) => name,
        None => spare,
    };
    first.len() * 100 + last.len() * 10 + arm.len()
}

fn part(whole: bool, v: &Vec<u8>) -> &[u8] {
    let seen = if whole { v } else { &v[1..] };
    println!("{} {:?}", seen.len(), seen.first());
    seen
}

fn three<'a>(n: u8, owned: &'a String, text: &'a str) -> &'a str {
    let chosen = match n {
        0 => owned,
        1 => {
            let _unused = 1;
            text
        }
        2 => return "left",
        _ => {
            if n > 9 {
                owned
            } else {
                text
            }
        }
    };
    chosen
}

fn nested(a: bool, b: bool, owned: &String, text: &str) -> usize {
    let it = if a {
        if b { owned } else { &owned }
    } else {
        text
    };
    it.len()
}

fn chained(name: Option<&String>, spare: &str) -> usize {
    let it = if let Some(name) = name
        && name.len() > 2
    {
        name
    } else {
        spare
    };
    it.len()
}

fn pair<'a>(keys: &[&'a str], long: usize) -> Option<(usize, &'a str)> {
    for (i, key) in keys.iter().enumerate() {
        if key.len() > long {
            return Some((i, key));
        }
    }
    None
}

fn sizes(v: &Vec<u8>, shared: &Rc<Vec<u8>>, boxed: &Box<Vec<u8>>) -> (&'static str, usize) {
    let all: (&[u8], &[u8], &Vec<u8>) = (v, shared, boxed);
    ("sizes", all.0.len() + all.1.len() + all.2.len())
}

trait Boat {
    fn beam(&self) -> u32;
}
struct Skiff;
struct Barge(u32);
impl Boat for Skiff {
    fn beam(&self) -> u32 {
        2
    }
}
impl Boat for Barge {
    fn beam(&self) -> u32 {
        self.0
    }
}

// the first says what it is, and the others are made that
fn boats(n: u32) -> u32 {
    let (skiff, barge) = (Skiff, Barge(4));
    let boxed = if n == 0 {
        Box::new(Skiff) as Box<dyn Boat>
    } else {
        Box::new(Barge(n))
    };
    let counted = if n == 0 {
        Rc::new(Skiff) as Rc<dyn Boat>
    } else {
        Rc::new(Barge(n))
    };
    let lent = if n == 0 { &skiff as &dyn Boat } else { &barge };
    let arm = match n {
        0 => Box::new(Skiff) as Box<dyn Boat>,
        1 => Box::new(Barge(1)),
        _ => {
            let wide = n * 10;
            Box::new(Barge(wide))
        }
    };
    let fleet: Vec<Box<dyn Boat>> = (0..=n)
        .map(|n| {
            if n == 0 {
                Box::new(Skiff) as Box<dyn Boat>
            } else {
                Box::new(Barge(n))
            }
        })
        .collect();
    let all: u32 = fleet.iter().map(|boat| boat.beam()).sum();
    boxed.beam() + counted.beam() + lent.beam() + arm.beam() * 100 + all * 10_000
}

fn main() {
    println!("{} {} {}", boats(0), boats(1), boats(3));
    let name = String::from("Fastnet");
    println!("{} {}", or_else(Some(&name), "Sole"), or_else(None, "Sole"));
    println!(
        "{:?} {:?}",
        part(true, &vec![1, 2, 3]),
        part(false, &vec![1, 2, 3])
    );
    for n in [0, 1, 2, 3, 10] {
        println!("{}", three(n, &name, "Lundy"));
    }
    println!(
        "{} {} {}",
        nested(true, true, &name, "a"),
        nested(true, false, &name, "a"),
        nested(false, false, &name, "a")
    );
    println!(
        "{} {}",
        chained(Some(&name), "x"),
        chained(Some(&"ab".to_string()), "x")
    );
    println!("{:?} {:?}", pair(&["a", "bcd"], 2), pair(&["a"], 2));
    println!(
        "{:?}",
        sizes(&vec![1], &Rc::new(vec![1, 2]), &Box::new(vec![1, 2, 3]))
    );

    let mixed = [&name, "Sole"];
    let mixed_too = ["Sole", &name];
    println!("{mixed:?} {mixed_too:?}");
    let listed = vec![&name, "Sole", &name];
    println!("{listed:?}");

    let twice = &&3;
    let once = &4;
    let either = if *once > 3 { twice } else { once };
    println!("{either}");
    let (mut a, b) = (1, 2);
    a += 1;
    let lent = if b > 1 { &mut a } else { &b };
    println!("{lent}");
    let labelled: Vec<(&str, &dyn Debug)> = vec![("a", &1), ("b", &"c"), ("d", &name)];
    println!("{labelled:?}");
    let boxed: (u8, Box<dyn Debug>) = (1, Box::new(2.5));
    println!("{boxed:?}");
}
