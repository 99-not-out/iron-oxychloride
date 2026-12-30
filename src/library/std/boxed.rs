// std::boxed: a Box.

use crate::any::Any;
use crate::borrow::{Borrow, BorrowMut};
use crate::error::Error;
use crate::fmt::{Debug, Display};
use crate::hash::{Hash, Hasher};
use crate::io::{BufRead, Read, Write};
use crate::ops::{Deref, DerefMut};

#[lisp = "box"]
pub struct Box<T: ?Sized>;

impl<T> Box<T> {
    pub fn new(value: T) -> Box<T>;
}

pointer!(Box);
impl<T: Clone> Clone for Box<T> {}
impl Default for Box<str> {}
impl Clone for Box<str> {}
impl<T> Default for Box<[T]> {}
impl<T: Clone> Clone for Box<[T]> {}
holding!(Box);
impl From<Box<str>> for Box<[u8]> {}
impl<T: ?Sized> AsMut<T> for Box<T> {}
impl<T: ?Sized> BorrowMut<T> for Box<T> {}
impl<T: ?Sized> Deref for Box<T> { type Target = T; }
impl<T: ?Sized> DerefMut for Box<T> {}

// text that is held in one, of chars and of pieces of text
macro_rules! boxed_text_of {
    ($($piece:ty),+) => {$(
        impl FromIterator<$piece> for Box<str> {}
    )+};
}
boxed_text_of!(char, &char, &str, String, Box<str>);

// A `Box<dyn Error>` From any error, and From the text of one.
impl<E: Error> From<E> for Box<dyn Error> {}
impl From<&str> for Box<dyn Error> {}
impl From<String> for Box<dyn Error> {}

// (each of these is, at run time, what it holds)
impl<H: ?Sized + Hasher> Hasher for Box<H> {}
impl<R: ?Sized + Read> Read for Box<R> {}
impl<B: ?Sized + BufRead> BufRead for Box<B> {}
impl<W: ?Sized + Write> Write for Box<W> {}

// What a panic is carried in is a type of its own here, and no Box: shown
// as `Any { .. }`, whatever it holds.
implement!(Debug for Box<dyn Any + Send>);
impl Deref for Box<dyn Any + Send> { type Target = dyn Any + Send; }
impl DerefMut for Box<dyn Any + Send> {}

unsupported! { type BoxedArrayIntoIter; }
