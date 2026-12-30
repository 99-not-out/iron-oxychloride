// What is said of a function that is called by the path of a trait or of a
// type: where the type has not got the trait, where it has no function of
// that name, and where what the function is called on is not given as the
// function takes it.

use std::collections::{HashMap, HashSet};
use std::ops::Add;
use std::str::FromStr;

struct Cobble;

#[derive(Clone)]
struct Flag(u8);

trait Laid {
    fn course(&self) -> String;
    fn fresh() -> Self;
    fn turned(self) -> Self;
}

impl Laid for Flag {
    fn course(&self) -> String {
        format!("flag {}", self.0)
    }
    fn fresh() -> Self {
        Flag(0)
    }
    fn turned(self) -> Self {
        Flag(self.0 + 1)
    }
}

// By the trait, of a type that has not got it: said of what is handed over,
// and where the type is in more than one place, of the path.
fn by_a_trait_of_the_library() {
    let cobble = Cobble;
    let _copy = Clone::clone(&cobble);
    let _text = ToString::to_string(&cobble);
    let _same = PartialEq::eq(&cobble, &cobble);
    let _order = Ord::cmp(&cobble, &cobble);
    let _half = PartialOrd::partial_cmp(&cobble, &cobble);
    let _seen: &str = AsRef::as_ref(&cobble);
}

fn by_a_trait_and_by_value() {
    let _least = Ord::max(Cobble, Cobble);
    let _byte: u8 = Into::into(Cobble);
    let _made: Cobble = Default::default();
}

fn by_a_trait_of_the_program() {
    let cobble = Cobble;
    let _name = Laid::course(&cobble);
    let _new: Cobble = Laid::fresh();
    let _over = Laid::turned(cobble);
}

fn by_the_trait_and_the_type() {
    let cobble = Cobble;
    let _copy = <Cobble as Clone>::clone(&cobble);
    let _text = <Cobble as ToString>::to_string(&cobble);
}

// By the type. A `clone` is Clone's whatever the type is.
fn cloned_by_the_type() {
    let cobble = Cobble;
    let _copy = Cobble::clone(&cobble);
    let _again = <Cobble>::clone(&cobble);
    let _owned = Cobble::to_owned(&cobble);
}

// Any other name is a function that the type has not got: for want of the
// trait that would give it one,
fn wanting_the_trait() {
    let cobble = Cobble;
    let _text = Cobble::to_string(&cobble);
    let _order = Cobble::cmp(&cobble, &cobble);
    let _half = Cobble::partial_cmp(&cobble, &cobble);
    let _seen: &str = Cobble::as_ref(&cobble);
    let _most = Cobble::max(Cobble, Cobble);
}

fn wanting_the_trait_though_cloned() {
    let flag = Flag(1);
    let _text = Flag::to_string(&flag);
    let _order = Flag::cmp(&flag, &flag);
}

// or for want of anything of that name at all.
fn not_there() {
    let cobble = Cobble;
    let flag = Flag(2);
    let _name = Cobble::course(&cobble);
    let _over = Cobble::turned(cobble);
    let _new = Cobble::fresh();
    let _made = Cobble::default();
    let _none = Flag::missing(&flag);
    let _laid = <Flag>::laid(3);
    let _zero = Flag::default();
}

fn not_there_with_the_trait_in_scope() {
    let _read = Cobble::from_str("x");
    let _both = Cobble::add(Cobble, Cobble);
    let _all = Cobble::from_iter(vec![1]);
}

// What only an iterator has, is said of what is none.
fn not_an_iterator() {
    let _next = Flag::next(&mut Flag(4));
    let _each = Flag::into_iter(Flag(5));
    let _many = Flag::count(Flag(6));
    let _gone = Cobble.into_iter();
}

// What a method of the library asks of a type is said of the path.
fn asked_by_the_method() {
    let _byte: u8 = Cobble::into(Cobble);
    let mut stock = HashMap::new();
    HashMap::insert(&mut stock, Cobble, 1);
    let mut seen = HashSet::new();
    HashSet::insert(&mut seen, Cobble);
}

// What it is called on is given as it is: nothing is borrowed for it.
fn not_as_it_is_taken() {
    let _copy = Clone::clone(Flag(1));
    let _again = Flag::clone(Flag(2));
    let _third = <Flag as Clone>::clone(Flag(3));
    let _other = Flag::clone(&7u8);
    let _text = ToString::to_string(5);
    let _word = u8::to_string(7);
    let _same = i64::clone(-4);
    let rest = vec![1].into_iter();
    let _next = Iterator::next(rest);
}

fn main() {}
