// `*` on what the library says is `Deref`: a String as the str that it
// holds, a Vec as its slice, a PathBuf as its Path. `borrow_mut()`, which is
// `BorrowMut`. And `Deref`, `DerefMut` and `Any` as bounds, with a program's
// own impl among what meets them.

use std::any::Any;
use std::borrow::BorrowMut;
use std::ffi::{OsStr, OsString};
use std::ops::{Deref, DerefMut};
use std::path::{Path, PathBuf};
use std::rc::Rc;

fn shout(text: &mut str) {
    text.make_ascii_uppercase();
}

fn longest(words: &[&str]) -> usize {
    words.iter().map(|w| w.len()).max().unwrap_or(0)
}

// a purse is its coins, to whoever looks into it
#[derive(Debug)]
struct Purse {
    coins: Vec<u32>,
}

impl Deref for Purse {
    type Target = Vec<u32>;
    fn deref(&self) -> &Vec<u32> {
        &self.coins
    }
}

impl DerefMut for Purse {
    fn deref_mut(&mut self) -> &mut Vec<u32> {
        &mut self.coins
    }
}

fn letters<D: Deref<Target = str>>(of: D) -> usize {
    of.len()
}

fn first<D: Deref<Target = [u8]>>(of: &D) -> Option<u8> {
    of.first().copied()
}

fn counted<D: Deref<Target = Vec<u32>>>(of: &D) -> usize {
    of.deref().len()
}

fn emptied<D: DerefMut<Target = Vec<u32>>>(of: &mut D) -> usize {
    let held = of.deref().len();
    of.deref_mut().clear();
    held
}

fn known<T: Any>(_: &T) -> bool {
    true
}

fn strings() {
    let mut name = String::from("kestrel");
    let as_text: &str = &*name;
    println!("{} {} {}", as_text, (*name).len(), &name[..3] == &(*name)[..3]);
    shout(&mut *name);
    match &*name {
        "KESTREL" => println!("shouted"),
        _ => println!("quiet"),
    }
    let by_reference = &name;
    let twice: &str = &**by_reference;
    println!("{} {}", twice, longest(&[&*name, "tern"]));
    let part = &mut *name;
    part.make_ascii_lowercase();
    println!("{}", name);

    let chart = PathBuf::from("/charts/north.txt");
    let path: &Path = &*chart;
    println!("{:?} {:?}", path.file_name(), (*chart).extension());
    let mast = OsString::from("mizzen");
    let plain: &OsStr = &*mast;
    println!("{:?} {}", plain, (*mast).len());
}

fn rows() {
    let mut depths = vec![30, 10, 20];
    let slice: &[i32] = &*depths;
    println!("{:?} {} {:?}", slice, (*depths).len(), (*depths).first());
    let part: &mut [i32] = &mut *depths;
    part.sort();
    (*depths)[0] = 5;
    println!("{:?}", depths);
    let by_reference = &mut depths;
    (**by_reference).reverse();
    let inner: &mut [i32] = &mut **by_reference;
    inner[1] += 1;
    println!("{:?}", depths);
    let words = vec![String::from("ebb"), String::from("flood")];
    let lengths: Vec<usize> = (*words).iter().map(|w| (**w).len()).collect();
    println!("{:?}", lengths);
}

fn lent_to_be_changed() {
    let mut marks = vec![1u8, 2, 3];
    let part: &mut [u8] = marks.borrow_mut();
    part[0] = 9;
    let whole: &mut Vec<u8> = marks.borrow_mut();
    whole.push(4);
    println!("{:?}", marks);
    let mut cry = String::from("ahoy");
    let text: &mut str = cry.borrow_mut();
    text.make_ascii_uppercase();
    let itself: &mut String = cry.borrow_mut();
    itself.push('!');
    println!("{}", cry);
    let mut fathoms = 5i32;
    {
        let lent: &mut i32 = fathoms.borrow_mut();
        *lent += 1;
    }
    let mut boxed = Box::new(7i32);
    {
        let lent: &mut i32 = boxed.borrow_mut();
        *lent *= 2;
    }
    let mut pair = [1u8, 2];
    {
        let lent: &mut [u8] = pair.borrow_mut();
        lent[1] = 20;
    }
    println!("{} {} {:?}", fathoms, boxed, pair);
}

fn under_bounds() {
    let boxed: Box<str> = Box::from("spar");
    let shared: Rc<str> = Rc::from("halyard");
    println!("{} {} {} {}", letters(String::from("mast")), letters("boom"), letters(boxed), letters(shared));
    let row = vec![4u8, 5];
    let fixed: Box<[u8]> = Box::from(vec![6u8, 7]);
    let empty: &[u8] = &[];
    println!("{:?} {:?} {:?}", first(&row), first(&fixed), first(&empty));

    let mut purse = Purse { coins: vec![1, 5] };
    purse.deref_mut().push(10);
    println!("{:?} {} {}", purse.deref(), purse.deref().len(), counted(&purse));
    println!("{} {:?}", emptied(&mut purse), purse);
    let mut boxed_row = Box::new(vec![2u32, 4, 6]);
    println!("{} {} {:?}", counted(&boxed_row), emptied(&mut boxed_row), boxed_row);

    let heard: Vec<&dyn Any> = vec![&5u8, &"five", &purse];
    println!("{} {} {} {}", heard.len(), known(&purse), known(&row), known(&String::new()));
}

fn main() {
    strings();
    rows();
    lent_to_be_changed();
    under_bounds();
}
