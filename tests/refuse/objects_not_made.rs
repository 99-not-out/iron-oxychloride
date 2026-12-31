// There is no object of a trait that has what a value alone does not say.

use std::fmt::Debug;

trait Maker {
    fn made() -> u8;
}
trait Shows {
    fn show<T: Debug>(&self, what: T) -> String;
}
trait Takes {
    fn take(&self, what: impl Debug) -> String;
}
trait Rated {
    const RATE: u8;
    fn rate(&self) -> u8 {
        Self::RATE
    }
}
trait Twin {
    fn twin(&self) -> Option<Self>
    where
        Self: std::marker::Sized + Clone;
    fn other(&self) -> Self;
}
trait Like {
    fn like(&self, other: &Self) -> bool;
}
trait Whole: Sized {
    fn whole(&self) -> u8;
}
trait Copied: Clone {
    fn copied(&self) -> u8;
}
trait Same: PartialEq {
    fn same(&self) -> u8;
}
trait Low: Maker {}

/// And of these there are: the methods that stand in the way are only for what
/// has a size.
trait Fine {
    type Out: PartialEq<u8>;
    fn made() -> Self
    where
        Self: Sized;
    fn mapped<F: Fn(u8) -> u8>(self, f: F) -> u8
    where
        Self: Sized,
    {
        f(self.fine())
    }
    fn fine(&self) -> u8;
    fn out(&self, from: Self::Out) -> Option<<Self as Fine>::Out>;
    fn long<'a>(&'a self, word: &'a str) -> &'a str;
    fn kept(self) -> u8;
}

fn made(_: &dyn Maker) {}
fn shows(_: Box<dyn Shows>) {}
fn takes(_: Option<Box<dyn Takes>>) {}
fn whole(_: &dyn Whole) {}
fn copied(_: &mut dyn Copied) {}
fn same(_: &dyn Same) {}
fn low(_: &dyn Low) {}
fn rated(_: Vec<Box<dyn Rated>>) {}
fn fine(_: &dyn Fine<Out = u8>) {}

fn in_a_body() {
    let _none: Option<&dyn Twin> = None;
    let _all = Vec::<Box<dyn Like>>::new();
}

fn of_the_library(_: &dyn Clone, _: &dyn std::hash::Hash, _: &dyn Into<u8>, _: Box<dyn Default>) {}

fn main() {
    in_a_body();
}
