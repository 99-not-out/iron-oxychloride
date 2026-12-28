// A generic type is Copy where its `impl Copy` says it is, and that need not
// be where its type arguments are: `impl<T> Copy for Slot<T> {}` asks
// nothing of `T`. Only `derive` asks it of every one of them.

use std::marker::PhantomData;

// a place on a shelf, which knows what is kept there and holds none of it
struct Slot<T> {
    at: usize,
    of: PhantomData<T>,
}

impl<T> Clone for Slot<T> {
    fn clone(&self) -> Self {
        *self
    }
}

impl<T> Copy for Slot<T> {}

struct Shelf<T> {
    kept: Vec<T>,
}

impl<T> Shelf<T> {
    fn put(&mut self, thing: T) -> Slot<T> {
        self.kept.push(thing);
        Slot { at: self.kept.len() - 1, of: PhantomData }
    }

    fn look(&self, slot: Slot<T>) -> &T {
        &self.kept[slot.at]
    }
}

// a look at something, which is no more than a reference to it
struct Glance<'a, T> {
    at: &'a T,
}

impl<'a, T> Clone for Glance<'a, T> {
    fn clone(&self) -> Self {
        Glance { at: self.at }
    }
}

impl<'a, T> Copy for Glance<'a, T> {}

fn seen_twice<T: std::fmt::Debug>(glance: Glance<T>) -> String {
    let first = glance;
    let second = glance;
    format!("{:?} and {:?}", first.at, second.at)
}

// one whose `impl` asks it of the first type argument, and not of the second
struct Labelled<V, L> {
    value: V,
    label: PhantomData<L>,
}

impl<V: Clone, L> Clone for Labelled<V, L> {
    fn clone(&self) -> Self {
        Labelled { value: self.value.clone(), label: PhantomData }
    }
}

impl<V: Copy, L> Copy for Labelled<V, L> {}

// one that is Copy for the one type that it is written out for
#[derive(Clone)]
struct Pair<T> {
    left: T,
    right: T,
}

impl Copy for Pair<u8> {}

// an enum
enum Mark<T> {
    Nowhere,
    At(usize, PhantomData<T>),
}

impl<T> Clone for Mark<T> {
    fn clone(&self) -> Self {
        *self
    }
}

impl<T> Copy for Mark<T> {}

// and a struct that is Copy by `derive`, made of them
#[derive(Clone, Copy)]
struct Span {
    from: Slot<String>,
    to: Slot<String>,
}

fn both<T>(slot: Slot<T>) -> (Slot<T>, Slot<T>) {
    (slot, slot)
}

fn main() {
    let mut shelf = Shelf { kept: Vec::new() };
    let jar = shelf.put(String::from("jar"));
    let tin = shelf.put(String::from("tin"));
    println!("{} {} {}", shelf.look(jar), shelf.look(tin), shelf.look(jar));

    // a copy is a value of its own
    let mut moved = jar;
    moved.at += 1;
    println!("{} {}", jar.at, moved.at);
    let mut row = vec![jar; 2];
    row[0].at = 7;
    println!("{} {} {}", jar.at, row[0].at, row[1].at);
    let again = jar.clone();
    let (one, other) = both(again);
    println!("{} {} {}", again.at, one.at, other.at);

    let span = Span { from: jar, to: tin };
    let same = span;
    println!("{} to {}, {} to {}", span.from.at, span.to.at, same.from.at, same.to.at);

    let words = vec![String::from("low"), String::from("tide")];
    let glance = Glance { at: &words };
    println!("{}", seen_twice(glance));
    println!("{}", seen_twice(glance));

    let weight: Labelled<u32, String> = Labelled { value: 12, label: PhantomData };
    let copied = weight;
    println!("{} {}", weight.value, copied.value);
    let name: Labelled<String, u8> = Labelled { value: String::from("moved"), label: PhantomData };
    let given = name;
    println!("{}", given.value);

    let bytes = Pair { left: 1u8, right: 2u8 };
    let mut others = bytes;
    others.left = 9;
    println!("{} {} {} {}", bytes.left, bytes.right, others.left, others.right);

    let mark: Mark<Vec<u8>> = Mark::At(3, PhantomData);
    let (a, b) = (mark, mark);
    let nowhere: Mark<String> = Mark::Nowhere;
    let (c, d) = (nowhere, nowhere);
    for found in [a, b] {
        if let Mark::At(at, _) = found {
            println!("at {}", at);
        }
    }
    println!("{} {}", matches!(c, Mark::Nowhere), matches!(d, Mark::Nowhere));

    // the standard library's own
    let nothing: PhantomData<String> = PhantomData;
    let (e, f) = (nothing, nothing);
    println!("{}", e == f);
}
