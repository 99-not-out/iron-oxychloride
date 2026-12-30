// A Box that is cloned is a Box: of a number, of text, of a row, of a struct; and what the clone
// holds is its own. And the library's types that are Copy are still there after they have been
// handed over.

use std::char::CharTryFromError;
use std::sync::mpsc;

#[derive(Debug, Clone, PartialEq)]
struct Buoy {
    name: String,
    depth: u32,
}

#[derive(Debug, Clone)]
struct Chain {
    link: Box<Buoy>,
    marks: Box<[u8]>,
}

fn copied<T: Copy>(x: T) -> (T, T) { (x, x) }

fn boxes() {
    let n: Box<i32> = Box::new(7);
    let mut m: Box<i32> = n.clone();
    *m += 1;
    println!("{} {}", n, m);

    let word: Box<String> = Box::new(String::from("kelp"));
    let mut other: Box<String> = word.clone();
    other.push('s');
    println!("{} {}", word, other);

    let text: Box<str> = Box::from("reef");
    let again: Box<str> = text.clone();
    println!("{} {} {}", text, again, text == again);

    let row: Box<[u8]> = Box::from(vec![1u8, 2, 3]);
    let mut second: Box<[u8]> = row.clone();
    second[0] = 9;
    println!("{:?} {:?}", row, second);

    let buoy = Box::new(Buoy { name: String::from("north"), depth: 12 });
    let mut moored: Box<Buoy> = buoy.clone();
    moored.depth += 30;
    moored.name.push_str("-east");
    println!("{:?} {:?} {}", buoy, moored, *buoy == *moored);

    let chain = Chain { link: buoy.clone(), marks: row.clone() };
    let mut spare = chain.clone();
    spare.link.depth = 1;
    spare.marks[2] = 0;
    println!("{:?} {:?}", chain, spare);

    let owned: Box<i32> = n.to_owned();
    println!("{}", owned);
}

fn copies() {
    // what a channel hands back when nobody is there to take it
    let (to, from) = mpsc::channel::<u8>();
    drop(from);
    let unsent = to.send(5).unwrap_err();
    let (a, b) = (unsent, unsent);
    println!("{:?} {:?}", a, b);
    let (to, _from) = mpsc::sync_channel::<u8>(0);
    let full = to.try_send(6).unwrap_err();
    let (c, d) = copied(full);
    println!("{:?} {:?}", c, d);
    // and what a char is not made from
    let no_char: CharTryFromError = char::try_from(0xD800u32).unwrap_err();
    let (e, f) = (no_char, no_char);
    println!("{:?} {:?}", e, f);
    let wide = u8::try_from('\u{100}').unwrap_err();
    let (g, h) = copied(wide);
    println!("{:?} {:?}", g, h);
}

fn main() {
    boxes();
    copies();
}
