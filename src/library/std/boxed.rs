// std::boxed: a Box.

use crate::borrow::{Borrow, BorrowMut};
use crate::error::Error;
use crate::fmt::{Debug, Display};
use crate::hash::{Hash, Hasher};
use crate::io::{BufRead, Read, Seek, Write};
use crate::mem::MaybeUninit;
use crate::ops::{Deref, DerefMut};
use crate::pin::Pin;

#[lisp = "box"]
pub struct Box<T: ?Sized>;

impl<T> Box<T> {
    pub fn new(value: T) -> Box<T>;
    pub fn pin(value: T) -> Pin<Box<T>>;
}

impl<T: ?Sized> Box<T> {
    pub fn leak<'a>(held: Box<T>) -> &'a mut T
    where
        T: 'a;
    pub fn into_raw(held: Box<T>) -> *mut T;
    pub unsafe fn from_raw(pointer: *mut T) -> Box<T>;
    pub fn into_pin(held: Box<T>) -> Pin<Box<T>>;
}
impl<T> Box<T> {
    pub fn new_uninit() -> Box<MaybeUninit<T>> { Box::new(MaybeUninit::uninit()) }
}
// (Rust has these in the impls of `[T]` and of `str`, each with a
// `self: Box<Self>`: a method of a Box all the same)
impl<T> Box<[T]> {
    pub fn into_vec(self) -> Vec<T> { Vec::from(self) }
}
impl Box<str> {
    pub fn into_string(self) -> String { String::from(self) }
    pub fn into_boxed_bytes(self) -> Box<[u8]> { Box::from(self) }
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
impl<S: ?Sized + Seek> Seek for Box<S> {}

unsupported! { type BoxedArrayIntoIter; }
