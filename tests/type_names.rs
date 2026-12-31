//! `std::any::type_name`: a type is called by the path that it is written at,
//! and one of the library's by where the library has it. And a default method
//! that asks what `Self` is gets the answer for each type.

use std::any::{type_name, type_name_of_val, Any, TypeId};
use std::borrow::Cow;
use std::cell::{Cell, RefCell};
use std::collections::{BTreeMap, BTreeSet, HashMap, HashSet, VecDeque};
use std::rc::Rc;
use std::sync::{atomic, Arc, Mutex};

struct Mast;

struct Rack<T, const N: usize>([T; N]);

struct View<'a, T>(&'a T);

mod deck {
    pub mod store {
        pub enum Sail {
            Jib,
        }
    }
    pub struct Locker<T>(pub T);
}

trait Named {
    fn name(&self) -> &'static str {
        type_name::<Self>()
    }
    fn short(&self) -> &'static str {
        last_part(self)
    }
    fn size(&self) -> usize
    where
        Self: Sized,
    {
        std::mem::size_of::<Self>()
    }
    fn is_a_byte(&self) -> bool
    where
        Self: 'static,
    {
        TypeId::of::<Self>() == TypeId::of::<u8>()
    }
}

fn last_part<T: ?Sized>(_: &T) -> &'static str {
    type_name::<T>().rsplit("::").next().unwrap()
}

impl Named for Mast {}
impl Named for u8 {}
impl Named for u32 {}
impl<T> Named for deck::Locker<T> {}
impl<T> Named for View<'_, T> {}

impl<T, const N: usize> Rack<T, N> {
    fn label(&self) -> String {
        format!("{} of {}", type_name::<Self>(), self.0.len())
    }
}

fn shown<T: ?Sized>() {
    println!("{}", type_name::<T>());
}

fn main() {
    shown::<i32>();
    shown::<&str>();
    shown::<(u8, [char; 4], &[bool], &mut f64)>();
    shown::<((), (i8,))>();
    shown::<fn(u8, &str) -> char>();
    shown::<fn()>();
    shown::<String>();
    shown::<Vec<Option<u8>>>();
    shown::<Result<(), std::fmt::Error>>();
    shown::<Box<dyn Any>>();
    shown::<Box<dyn Fn(i32) -> i32>>();
    shown::<HashMap<String, HashSet<u8>>>();
    shown::<BTreeMap<u8, BTreeSet<char>>>();
    shown::<VecDeque<Cow<'static, str>>>();
    shown::<Rc<RefCell<Cell<i64>>>>();
    shown::<Arc<Mutex<atomic::AtomicUsize>>>();
    shown::<std::ops::Range<usize>>();
    shown::<std::num::ParseIntError>();
    shown::<std::io::Error>();
    shown::<std::time::Duration>();
    shown::<std::path::PathBuf>();
    shown::<std::collections::hash_map::Entry<u8, u8>>();
    shown::<dyn std::error::Error>();
    shown::<Mast>();
    shown::<deck::Locker<deck::store::Sail>>();
    shown::<View<Mast>>();
    shown::<dyn Named>();

    struct Inside;
    shown::<Vec<Inside>>();
    println!("{}", Rack(["a", "b"]).label());
    println!("{} {}", type_name_of_val(&1.5), type_name_of_val("x"));
    println!("{}", type_name_of_val(&[Some(1u16)]));

    println!("{} {} {}", Mast.name(), Mast.short(), Mast.is_a_byte());
    println!("{} {} {}", 1u8.name(), 1u8.size(), 1u8.is_a_byte());
    println!("{} {} {}", 1u32.short(), 1u32.size(), 1u32.is_a_byte());
    println!("{}", deck::Locker(deck::store::Sail::Jib).name());
    println!("{}", View(&Mast).name());
    let held: [Box<dyn Named>; 3] = [Box::new(Mast), Box::new(7u8), Box::new(deck::Locker('x'))];
    for one in &held {
        println!("{} {}", one.name(), one.is_a_byte());
    }
}
