// Every method that an Option has here, called as a method, by its path, and
// handed over as a value; on an Option, on a reference to one and on a Box of
// one; with what is thrown away on the way dropped when Rust drops it.

use std::rc::Rc;

struct Flare(&'static str);

impl Drop for Flare {
    fn drop(&mut self) {
        println!("    flare {} out", self.0);
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Default)]
struct Buoy {
    reach: u32,
}

fn asking() {
    let lit: Option<u32> = Some(14);
    let dark: Option<u32> = None;
    println!("{} {} {} {}", lit.is_some(), lit.is_none(), dark.is_some(), dark.is_none());
    println!("{} {}", lit.is_some_and(|n| n > 10), dark.is_some_and(|n| n > 10));
    println!("{} {}", Option::is_some(&lit), Option::<u32>::is_none(&dark));
    let behind = &lit;
    let boxed = Box::new(dark);
    println!("{} {} {}", behind.is_some(), boxed.is_none(), behind.unwrap());
}

fn taking_out() {
    let lit = Some(Buoy { reach: 3 });
    let dark: Option<Buoy> = None;
    println!("{:?} {:?}", lit.unwrap(), lit.expect("a buoy"));
    println!("{:?} {:?}", lit.unwrap_or(Buoy { reach: 9 }), dark.unwrap_or(Buoy { reach: 9 }));
    println!("{:?} {:?}", lit.unwrap_or_default(), dark.unwrap_or_default());
    println!("{:?}", dark.unwrap_or_else(|| Buoy { reach: 40 }));
    println!("{:?}", Option::unwrap_or(dark, Buoy { reach: 5 }));
    let all: Vec<u32> = vec![Some(1), Some(2)].into_iter().map(Option::unwrap).collect();
    println!("{:?}", all);
    let spare = Some(Flare("spare")).unwrap_or(Flare("unused"));
    println!("  kept {}", spare.0);
    let lone = None.unwrap_or(Flare("fallback"));
    println!("  kept {}", lone.0);
}

fn changing() {
    let lit = Some(6u32);
    let dark: Option<u32> = None;
    println!("{:?} {:?}", lit.map(|n| n * 2), dark.map(|n| n * 2));
    println!("{} {}", lit.map_or(0, |n| n + 1), dark.map_or(0, |n| n + 1));
    println!("{} {}", lit.map_or_else(|| 100, |n| n + 1), dark.map_or_else(|| 100, |n| n + 1));
    println!("{:?} {:?}", lit.and_then(|n| n.checked_sub(7)), lit.and_then(|n| n.checked_sub(5)));
    println!("{:?} {:?}", lit.filter(|n| n % 2 == 0), lit.filter(|n| n % 2 == 1));
    println!("{:?} {:?}", lit.ok_or("none"), dark.ok_or("none"));
    println!("{:?} {:?}", lit.ok_or_else(|| "made"), dark.ok_or_else(|| "made"));
    let words = Option::map(Some("reef"), str::len);
    println!("{:?}", words);
    let burnt = Some(Flare("filtered")).filter(|flare| flare.0.len() > 20);
    println!("  left {}", burnt.is_some());
    let missed: Result<u8, Flare> = Some(1u8).ok_or(Flare("no error"));
    println!("  {}", missed.is_ok());
}

fn together() {
    let lit = Some(2u8);
    let other = Some('k');
    let dark: Option<u8> = None;
    println!("{:?} {:?}", lit.and(other), dark.and(other));
    println!("{:?} {:?} {:?}", lit.or(Some(9)), dark.or(Some(9)), dark.or(None));
    println!("{:?} {:?}", lit.or_else(|| Some(7)), dark.or_else(|| Some(7)));
    println!("{:?} {:?} {:?}", lit.xor(None), lit.xor(Some(1)), dark.xor(Some(1)));
    println!("{:?} {:?}", lit.zip(other), dark.zip(other));
    println!("{:?}", Option::zip(Some("a"), Some(1.5)));
    let first = Some(Flare("first")).or(Some(Flare("second")));
    println!("  or kept {}", first.map_or("none", |flare| flare.0));
    let neither = Some(Flare("left")).xor(Some(Flare("right")));
    println!("  xor kept {}", neither.is_some());
    let paired = Some(Flare("paired")).zip(None::<u8>);
    println!("  zip kept {}", paired.is_some());
    let second = Some(Flare("passed over")).and(Some(4));
    println!("  and gave {:?}", second);
}

fn in_place() {
    let mut slot: Option<String> = None;
    println!("{:?}", slot.take());
    slot.insert(String::from("lamp")).push('s');
    println!("{:?}", slot);
    println!("{:?} {:?}", slot.replace(String::from("bell")), slot);
    println!("{:?} {:?}", slot.take(), slot);
    slot.get_or_insert(String::from("horn")).push('!');
    slot.get_or_insert(String::from("unused")).push('?');
    println!("{:?}", slot);
    let mut count: Option<u32> = None;
    *count.get_or_insert_with(|| 10) += 1;
    *count.get_or_insert_with(|| 50) += 1;
    println!("{:?}", count);
    if let Some(n) = count.as_mut() {
        *n *= 3;
    }
    println!("{:?} {:?}", count, count.as_ref().map(|n| *n + 1));
    let mut flare = Some(Flare("old"));
    println!("  replacing");
    let was = flare.replace(Flare("new"));
    println!("  was {}", was.map_or("none", |f| f.0));
    println!("  inserting");
    flare.insert(Flare("newest"));
    println!("  keeping");
    flare.get_or_insert(Flare("not wanted"));
    println!("  done");
}

fn views() {
    let name: Option<String> = Some(String::from("skerry"));
    let view: Option<&str> = name.as_deref();
    println!("{:?} {}", view, name.as_deref().map_or(0, |text| text.len()));
    let row: Option<Vec<u8>> = Some(vec![4, 5]);
    println!("{:?}", row.as_deref().map(|items| items.len()));
    let boxed: Option<Box<Buoy>> = Some(Box::new(Buoy { reach: 8 }));
    println!("{:?}", boxed.as_deref().map(|buoy| buoy.reach));
    let shared: Option<Rc<String>> = Some(Rc::new(String::from("shoal")));
    let inside: Option<&String> = shared.as_deref();
    println!("{:?}", inside.map(|text| text.len()));
    let mut wide: Option<String> = Some(String::from("wide"));
    if let Some(text) = wide.as_deref_mut() {
        text.make_ascii_uppercase();
    }
    println!("{:?}", wide);
    let mut tall: Option<Vec<u8>> = Some(vec![3, 1, 2]);
    if let Some(items) = tall.as_deref_mut() {
        items.sort();
    }
    println!("{:?}", tall);
    let buoy = Buoy { reach: 2 };
    let lent = Some(&buoy);
    println!("{:?} {:?}", lent.copied(), lent.cloned());
    let mut other = Buoy { reach: 5 };
    let changed = Some(&mut other);
    println!("{:?}", changed.cloned());
    let again = Some(&mut other);
    println!("{:?}", again.copied());
    let word = String::from("cairn");
    let held = Some(&word);
    let owned: Option<String> = held.cloned();
    println!("{:?}", owned);
}

fn shapes() {
    let nested: Option<Option<u8>> = Some(Some(3));
    let hollow: Option<Option<u8>> = Some(None);
    println!("{:?} {:?} {:?}", nested.flatten(), hollow.flatten(), None::<Option<u8>>.flatten());
    let good: Option<Result<u8, String>> = Some(Ok(1));
    let bad: Option<Result<u8, String>> = Some(Err(String::from("split")));
    let none: Option<Result<u8, String>> = None;
    println!("{:?} {:?} {:?}", good.transpose(), bad.transpose(), none.transpose());
    let lit = Some(21u8);
    let dark: Option<u8> = None;
    println!("{:?} {:?}", lit.iter().collect::<Vec<_>>(), dark.iter().count());
    println!("{:?}", lit.iter().rev().map(|n| n + 1).next());
    for n in lit.iter() {
        println!("{}", n);
    }
}

// (in a body that is written for any type, what a Box of a struct of that
// type dereferences to is known all the same)
struct Link<T> {
    item: T,
    next: Option<Box<Link<T>>>,
}

struct Chain<T> {
    head: Option<Box<Link<T>>>,
}

impl<T> Chain<T> {
    fn first(&self) -> Option<&T> {
        self.head.as_deref().map(|link| &link.item)
    }

    fn second(&self) -> Option<&T> {
        let first: Option<&Link<T>> = self.head.as_deref();
        first.and_then(|link| link.next.as_deref()).map(|link| &link.item)
    }

    fn raise_first(&mut self, with: T) -> Option<T> {
        self.head.as_deref_mut().map(|link| std::mem::replace(&mut link.item, with))
    }
}

fn of_any<T: Default + Clone>(held: &Option<T>, spare: T) -> (T, T, bool) {
    let first = held.clone().unwrap_or_default();
    let second = held.clone().unwrap_or(spare);
    (first, second, held.as_ref().is_some())
}

fn longest<'a>(first: Option<&'a str>, second: &'a str) -> &'a str {
    first.filter(|text| text.len() > second.len()).unwrap_or(second)
}

fn main() {
    asking();
    taking_out();
    changing();
    together();
    in_place();
    views();
    shapes();
    println!("{:?}", of_any(&Some(7u8), 2));
    println!("{:?}", of_any(&None::<String>, String::from("spare")));
    println!("{} {}", longest(Some("headland"), "bay"), longest(None, "bay"));
    let tail = Link { item: 9, next: None };
    let mut chain = Chain { head: Some(Box::new(Link { item: 4, next: Some(Box::new(tail)) })) };
    println!("{:?} {:?}", chain.first(), chain.second());
    println!("{:?} {:?}", chain.raise_first(40), chain.first());
}
