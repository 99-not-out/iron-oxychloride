// A trait that has no functions, given to types of the library's iterators by
// their names: a mark, which a bound asks for.
use std::fmt::Debug;
use std::{iter, option, slice};

trait Plain {}

impl<T> Plain for iter::Empty<T> {}
impl<'a, T> Plain for slice::Iter<'a, T> {}
impl<'a, T> Plain for slice::IterMut<'a, T> {}
impl<'a, T> Plain for option::IntoIter<&'a T> {}
impl<T: Plain + ?Sized> Plain for Box<T> {}

struct Kept<I: Plain>(I);

impl<I: Iterator + Plain> Kept<I>
where
    I::Item: Debug,
{
    fn shown(self) -> Vec<String> {
        self.0.map(|item| format!("{item:?}")).collect()
    }
}

fn count<I: Iterator + Plain>(items: I) -> usize {
    items.count()
}

fn main() {
    let mut depths = [4, 9, 2];
    println!("{}", count(iter::empty::<u8>()));
    println!("{:?}", Kept(depths.iter()).shown());
    println!("{}", count(Box::new(depths.iter())));
    for depth in Kept(depths.iter_mut()).0 {
        *depth += 1;
    }
    println!("{depths:?} {:?}", Kept(Some(&depths).into_iter()).shown());
}
