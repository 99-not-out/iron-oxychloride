// A reference to a `&mut` does where the `&mut` itself is wanted: what that
// one refers to is lent anew.

use std::cell::RefCell;
use std::ops::{Deref, DerefMut};
use std::rc::Rc;

fn load(hold: &mut Vec<u32>) {
    hold.push(hold.len() as u32);
}

fn weight(hold: &[u32]) -> u32 {
    hold.iter().sum()
}

fn bump(n: &mut u32) {
    *n += 1;
}

fn read(n: &u32) -> u32 {
    *n
}

#[derive(Debug)]
enum Flag {
    Down,
    Up(u32),
}

fn hoist(flag: &mut Flag) {
    *flag = match flag {
        Flag::Down => Flag::Up(1),
        Flag::Up(n) => Flag::Up(*n + 1),
    };
}

// one of a generic struct that is handed a `&mut` for its T
struct Kept<T>(T);

impl<T> Kept<T> {
    fn value_mut(&mut self) -> &mut T {
        &mut self.0
    }
}

trait Visit {
    fn visit(&mut self, name: &mut String);
}

struct Louder;

impl Visit for Louder {
    fn visit(&mut self, name: &mut String) {
        name.push('!');
    }
}

fn walk<V: Visit + ?Sized>(visitor: &mut V, names: &mut [String]) {
    for mut kept in names.iter_mut().map(Kept) {
        let name = kept.value_mut();
        visitor.visit(name);
    }
}

// a pointer of the program's own on the way
#[derive(Default)]
struct Hold {
    cargo: Vec<u32>,
    opened: u32,
}

impl Deref for Hold {
    type Target = Vec<u32>;
    fn deref(&self) -> &Vec<u32> {
        &self.cargo
    }
}

impl DerefMut for Hold {
    fn deref_mut(&mut self) -> &mut Vec<u32> {
        self.opened += 1;
        &mut self.cargo
    }
}

fn inner<'a>(outer: &'a mut &mut String) -> &'a mut String {
    outer
}

fn main() {
    let mut hold = vec![7];
    {
        let mut lent = &mut hold;
        let again = &mut lent;
        load(again);
        load(again);
        println!("{} {}", weight(again), weight(&lent));
    }
    println!("{hold:?}");

    let mut n = 3;
    let mut once = &mut n;
    let mut twice = &mut once;
    bump(&mut twice);
    bump(twice);
    println!("{} {} {}", read(&twice), read(&&twice), read(twice));
    println!("{n}");

    let mut flag = Flag::Down;
    let mut lent = &mut flag;
    hoist(&mut lent);
    hoist(&mut lent);
    println!("{flag:?}");

    let mut names = ["bow".to_string(), "stern".to_string()];
    walk(&mut Louder, &mut names);
    println!("{names:?}");

    let mut own = Hold::default();
    let mut lent = &mut own;
    load(&mut lent);
    load(&mut &mut lent);
    println!("{} of {}", weight(&lent), lent.opened);

    let cell = RefCell::new(vec![1]);
    {
        let mut guard = cell.borrow_mut();
        let mut lent = &mut guard;
        load(&mut lent);
    }
    println!("{cell:?}");
    let mut shared = Rc::new(vec![4, 5]);
    let lent = &mut shared;
    println!("{}", weight(&lent));

    let mut text = String::from("a");
    let mut lent = &mut text;
    inner(&mut lent).push('b');
    let whole: &mut String = &mut lent;
    whole.push('c');
    let row: &mut str = &mut lent;
    row.make_ascii_uppercase();
    println!("{text}");

    let mut counts = [1, 2, 3];
    for mut count in counts.iter_mut() {
        bump(&mut count);
    }
    println!("{counts:?}");
}
