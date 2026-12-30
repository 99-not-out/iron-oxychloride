// Which method a call is: what it is called on is tried as it is, then
// borrowed, then borrowed to be changed, and each time what the type has of
// its own comes before what a trait gives it. And of the traits, those that
// are in scope where the call is.

use std::cell::RefCell;
use std::collections::HashMap;
use std::rc::Rc;

#[derive(Debug)]
struct Lamp(u8);
impl Lamp {
    fn glow(&self) -> &'static str {
        "its own, by reference"
    }
    fn dim(&mut self) -> &'static str {
        "its own, to be changed"
    }
    fn off(self) -> &'static str {
        "its own, by value"
    }
}
trait Burn {
    fn glow(self) -> &'static str;
    fn dim(&self) -> &'static str;
    fn off(&self) -> &'static str;
}
impl Burn for Lamp {
    fn glow(self) -> &'static str {
        "the trait's, by value"
    }
    fn dim(&self) -> &'static str {
        "the trait's, by reference"
    }
    fn off(&self) -> &'static str {
        "the trait's, by reference"
    }
}

trait Weigh {
    fn weigh(&self) -> String;
}
impl Weigh for u8 {
    fn weigh(&self) -> String {
        format!("u8 {}", self)
    }
}
impl Weigh for &u8 {
    fn weigh(&self) -> String {
        format!("&u8 {}", self)
    }
}

trait Take {
    fn take_in(self) -> String;
}
impl Take for Vec<u8> {
    fn take_in(self) -> String {
        format!("Vec {}", self.len())
    }
}
impl Take for &Vec<u8> {
    fn take_in(self) -> String {
        format!("&Vec {}", self.len())
    }
}
impl Take for &[u8] {
    fn take_in(self) -> String {
        format!("&[u8] {}", self.len())
    }
}

struct Tray {
    held: Vec<u8>,
}
impl Tray {
    fn clone(&self) -> usize {
        self.held.len()
    }
    fn max(self, more: usize) -> usize {
        self.held.len() + more
    }
}
impl PartialEq for Tray {
    fn eq(&self, other: &Self) -> bool {
        self.held.len() == other.held.len()
    }
}
impl Eq for Tray {}
impl PartialOrd for Tray {
    fn partial_cmp(&self, other: &Self) -> Option<std::cmp::Ordering> {
        Some(self.cmp(other))
    }
}
impl Ord for Tray {
    fn cmp(&self, other: &Self) -> std::cmp::Ordering {
        self.held.len().cmp(&other.held.len())
    }
}

trait Shout {
    fn to_string(&self) -> String;
}
struct Horn;
impl Shout for Horn {
    fn to_string(&self) -> String {
        "HONK".to_owned()
    }
}

mod a {
    use std::borrow::Borrow;
    pub fn len<K: Borrow<str>>(k: K) -> usize {
        k.borrow().len()
    }
    pub fn lent(k: &String) -> usize {
        let s: &str = k.borrow();
        s.len()
    }
}
fn in_scope() {
    let shared = Rc::new(RefCell::new(vec![1, 2]));
    shared.borrow_mut().push(3);
    println!(
        "{} {}",
        shared.borrow().len(),
        a::len("abc") + a::len(String::from("de")) + a::lent(&"xyz".to_string())
    );
    {
        use std::ops::Add as _;
        println!("{}", 3.add(4));
    }
    let mut m: HashMap<String, Vec<i32>> = HashMap::new();
    m.entry("k".into()).or_default().extend([1, 2]);
    m.get_mut("k").unwrap().extend(&[4]);
    println!("{:?}", m["k"].iter().max());
}

fn main() {
    println!("{}", Lamp(1).glow());
    println!("{}", (&Lamp(1)).glow());
    println!("{}", (&&Lamp(1)).glow());
    println!("{}", Lamp(1).dim());
    println!("{}", (&Lamp(1)).dim());
    println!("{}", (&mut Lamp(1)).dim());
    println!("{}", Lamp(1).off());
    println!("{}", (&Lamp(1)).off());
    println!("{}", Box::new(Lamp(1)).glow());

    let n = 4u8;
    println!(
        "{} {} {} {}",
        n.weigh(),
        (&n).weigh(),
        (&&n).weigh(),
        (&&&n).weigh()
    );

    let mut row = vec![1u8, 2];
    println!("{}", (&row).take_in());
    println!("{}", row[1..].take_in());
    println!("{}", row.clone().take_in());
    println!("{}", (&&row).take_in());

    let tray = Tray {
        held: vec![1, 2, 3],
    };
    println!("{} {}", tray.clone(), (&tray).clone());
    println!("{}", (&tray).max(&Tray { held: vec![] }).held.len());
    println!("{}", tray.max(5));
    println!("{}", Horn.to_string());

    let rows = vec![vec![1, 2], vec![3]];
    for row in (&rows).into_iter() {
        print!("{} ", row.len());
    }
    for row in rows.iter() {
        for n in row.into_iter() {
            let n: &i32 = n;
            print!("{} ", n);
        }
    }
    for mut row in rows.into_iter() {
        for n in (&mut row).into_iter() {
            *n += 1;
        }
        print!("{:?} ", row);
    }
    println!();
    in_scope();
}
