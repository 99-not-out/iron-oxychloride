// `==` and `<` are the methods of PartialEq and PartialOrd, of the type on
// the left as it is, with the type on the right for the trait's own
// argument. Where nothing compares the type on the left, that is said of the
// operator; where one impl does, what is on the right is to be what it
// takes; and where several do and none takes what is on the right, that is
// said in the trait's words.

use std::collections::{BinaryHeap, HashMap, VecDeque};
use std::path::PathBuf;
use std::rc::Rc;

struct Bare {
    weight: u32,
}

#[derive(Debug, PartialEq)]
struct Peg {
    girth: u32,
}

#[derive(Debug, PartialEq, PartialOrd)]
struct Dowel {
    length: f64,
}

struct Mute;

impl PartialEq for Mute {
    fn eq(&self, _other: &Mute) -> bool {
        true
    }
}

fn weigh(bare: &Bare) -> u32 {
    bare.weight
}

fn main() {
    let bare = Bare { weight: 1 };
    let other = Bare { weight: 2 };
    let peg = Peg { girth: 3 };
    let pin = Peg { girth: 4 };
    let dowel = Dowel { length: 1.5 };
    let count = 7i32;
    let small = 3u8;
    let name = String::from("ash");
    let word = "elm";
    let row = vec![1u8, 2, 3];
    let heap: BinaryHeap<i32> = BinaryHeap::new();
    let table: HashMap<u8, u8> = HashMap::new();
    let queue: VecDeque<u8> = VecDeque::new();
    let shared = Rc::new(5i32);
    let boxed = Box::new(5i32);
    let maybe = Some(4i32);
    let path = PathBuf::from("a/b");
    let pair = (1, String::new());

    // nothing compares a value of the type on the left
    let a = bare == other;
    let b = bare != other;
    let c = bare < other;
    let d = peg < pin;
    let e = peg >= pin;
    let f = heap == heap;
    let g = table < table;
    let h = &bare == &other;
    let i = &&peg < &&pin;
    let j = weigh(&bare) == bare;

    // one impl for the type on the left: the right is to be what it takes
    let k = small == count;
    let l = count == 2.5;
    let m = count < 2.5;
    let n = peg == &pin;
    let o = maybe == 4;
    let p = dowel == 1.5;
    let q = boxed == 5;
    let r = shared < 9;
    let s = name < word;
    let t = &count < count;
    let u = (1, "a") == pair;
    let v = count == true;
    let w = 'c' < "c";

    // several impls for the type on the left, and none takes the right
    let x = 1 == "one";
    let y = &peg == pin;
    let z = name == 5;
    let aa = word == 'e';
    let ab = row == "abc";
    let ac = &count == count;
    let ad = path == 5;
    let ae = word == name.len();
    let af = [1u8, 2] == [1u8, 2, 3];
    let ag = queue == word;

    // two numbers, or a number and a bool or a char: both are said
    let ah = 2.5 < 1;
    let ai = 1 == true;
    let aj = 2.5 == 'c';

    // and in what `assert_eq!` compares
    assert_eq!(bare, other);
    assert_ne!(bare, other, "weights {} and {}", bare.weight, other.weight);
    assert_eq!(peg, &pin);
    assert_eq!(small, count);
    assert_ne!(peg, 2.5);
    assert_eq!(&peg, pin);
    assert_eq!(1, "one");
    assert_eq!(2.5, 1);
    assert_eq!(Mute, Mute);
    debug_assert_eq!(count, "seven");
    debug_assert_ne!(peg, count);
}
