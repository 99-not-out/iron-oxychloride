// What a `Deref` of the program's leads to is lent, and only lent: it is not
// moved out, it is changed only by way of a `DerefMut`, and it is lent for as
// long as what it was reached through.
use std::ops::{Deref, DerefMut};

struct Cargo {
    label: String,
    weight: u32,
    marks: Vec<u32>,
}

struct Sealed(Cargo);

impl Deref for Sealed {
    type Target = Cargo;
    fn deref(&self) -> &Cargo {
        &self.0
    }
}

struct Open(Cargo);

impl Deref for Open {
    type Target = Cargo;
    fn deref(&self) -> &Cargo {
        &self.0
    }
}

impl DerefMut for Open {
    fn deref_mut(&mut self) -> &mut Cargo {
        &mut self.0
    }
}

impl Cargo {
    fn load(&mut self, by: u32) {
        self.weight += by;
    }
    fn into_label(self) -> String {
        self.label
    }
}

fn weigh(cargo: &mut Cargo) -> u32 {
    cargo.weight
}

fn crate_of(weight: u32) -> Cargo {
    Cargo {
        label: String::from("tea"),
        weight,
        marks: vec![weight],
    }
}

fn moved_out(sealed: Sealed, open: Open) {
    let label = sealed.label;
    let whole = *open;
    let named = sealed.into_label();
    println!("{label} {} {named}", whole.weight);
}

fn changed(mut sealed: Sealed) {
    sealed.weight = 3;
    sealed.weight += 1;
    sealed.load(2);
    sealed.marks[0] = 5;
    sealed.marks.push(6);
    *sealed = crate_of(1);
    let held = &mut sealed.marks;
    held.clear();
    println!("{}", weigh(&mut sealed));
}

fn lent(mut open: Open) {
    let first = &open.marks[0];
    open.load(1);
    println!("{first}");
    let one = &mut open.weight;
    let other = &mut open.marks;
    *one += 1;
    other.clear();
    let label: &str = &open.label;
    drop(open);
    println!("{label}");
}

fn kept<'a>() -> &'a Cargo {
    let sealed = Sealed(crate_of(8));
    &sealed
}

fn main() {
    moved_out(Sealed(crate_of(1)), Open(crate_of(2)));
    changed(Sealed(crate_of(3)));
    lent(Open(crate_of(4)));
    println!("{}", kept().weight);
}
