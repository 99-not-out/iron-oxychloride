// What a bound says of a type parameter comes before what another trait gives
// to every type: `T::read` is the function of `T: Read`, whether or not a
// second trait that has a `read` is in scope.
use std::ops::Range;
use std::vec::IntoIter;

mod log {
    pub trait Read: Sized {
        const LINES: u8 = 1;
        fn read(text: &str) -> Self;
        fn shown(&self) -> String;
    }

    impl Read for usize {
        fn read(text: &str) -> usize {
            text.len()
        }
        fn shown(&self) -> String {
            format!("{self} letters")
        }
    }
}

// Given to all that the other is given to, as a crate does that wants a name
// of its own for the same thing.
trait Quoted: Sized {
    const LINES: u8 = 2;
    fn read(text: &str) -> Self;
    fn shown(&self) -> String;
}

impl<T: log::Read> Quoted for T {
    fn read(text: &str) -> T {
        <T as log::Read>::read(text.trim_matches('"'))
    }
    fn shown(&self) -> String {
        format!("quoted {}", log::Read::shown(self))
    }
}

trait Entry: log::Read {}
impl Entry for usize {}

struct Page<'a>(&'a str);

impl Page<'_> {
    fn by<T>(&self, read: fn(&str) -> T) -> T {
        read(self.0)
    }
    fn whole<T: log::Read>(&self) -> T {
        self.by(T::read)
    }
    fn quoted<T: Quoted>(&self) -> T {
        self.by(T::read)
    }
    fn entry<T: Entry>(&self) -> (T, u8) {
        (T::read(self.0), T::LINES)
    }
}

fn told<T: log::Read>(item: T) -> String {
    format!("{}, {}, {}", item.shown(), T::shown(&item), T::LINES)
}

// Of `I::Item` a bound is no more than an impl: the trait that is in scope is
// the one that is called.
fn told_of<I: Iterator>(mut items: I) -> Option<String>
where
    I::Item: log::Read,
{
    items.next().map(|item| item.shown())
}

// What an iterator is an iterator of is known from its type alone.
fn first<I: Iterator>() -> (I::Item, String)
where
    I::Item: Default + std::fmt::Debug,
{
    (
        I::Item::default(),
        format!("{:?}", <I::Item as Default>::default()),
    )
}

fn main() {
    let page = Page("\"abc\"");
    println!("{} {}", page.whole::<usize>(), page.quoted::<usize>());
    println!("{:?}", page.entry::<usize>());
    println!("{}", told(3usize));
    println!("{:?}", told_of([7usize].into_iter()));
    println!(
        "{:?} {:?}",
        first::<IntoIter<String>>(),
        first::<Range<u8>>()
    );
}
