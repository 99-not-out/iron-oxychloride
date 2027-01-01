// std::borrow: what lends what, and what owns what a reference lends.

use crate::error::Error;
use crate::ffi::{OsStr, OsString};
use crate::fmt::{Debug, Display};
use crate::hash::Hash;
use crate::ops::{Add, AddAssign, Deref};
use crate::path::{Path, PathBuf};
use crate::rc::Rc;
use crate::sync::Arc;

pub trait Borrow<Borrowed> { fn borrow(&self) -> &Borrowed; }
pub trait BorrowMut<Borrowed>: Borrow<Borrowed> { fn borrow_mut(&mut self) -> &mut Borrowed; }
#[alloc]
pub trait ToOwned {
    type Owned: Borrow<Self>;
    fn to_owned(&self) -> Self::Owned;
    #[provided] #[unsupported]
    fn clone_into(&self, target: &mut Self::Owned);
}

impl<T: ?Sized> Borrow<T> for T {}
impl<T: ?Sized> Borrow<T> for &T {}
impl<T: ?Sized> Borrow<T> for &mut T {}
impl<T, const N: usize> Borrow<[T]> for [T; N] {}

impl<T: ?Sized> BorrowMut<T> for T {}
impl<T: ?Sized> BorrowMut<T> for &mut T {}
impl<T, const N: usize> BorrowMut<[T]> for [T; N] {}

impl ToOwned for str { type Owned = String; }
impl<T: Clone> ToOwned for [T] { type Owned = Vec<T>; }
impl<T: Clone> ToOwned for T { type Owned = T; }

// What is lent for as long as that will do, and is owned from when it has to
// be. A program may match the one or the other. What is behind it is looked
// at through it, whichever it is; so the runtime has the two variants, the
// same two for every Cow (rt-rc.lisp).
#[alloc]
#[records = "cow"]
pub enum Cow<'a, B: ?Sized + ToOwned + 'a> {
    Borrowed(&'a B),
    Owned(<B as ToOwned>::Owned),
}

impl<B: ?Sized + ToOwned> Cow<'_, B> {
    pub fn to_mut(&mut self) -> &mut <B as ToOwned>::Owned {
        if let Cow::Borrowed(lent) = *self {
            *self = Cow::Owned(lent.to_owned());
        }
        match self {
            Cow::Owned(own) => own,
            Cow::Borrowed(_) => unreachable!(),
        }
    }
    pub fn into_owned(self) -> <B as ToOwned>::Owned {
        match self {
            Cow::Borrowed(lent) => lent.to_owned(),
            Cow::Owned(own) => own,
        }
    }
}

impl<B: ?Sized + ToOwned> Clone for Cow<'_, B> {}
impl<B: ?Sized + ToOwned> Deref for Cow<'_, B> { type Target = B; }
impl<B: ?Sized + ToOwned> Borrow<B> for Cow<'_, B> {}
impl<T: ?Sized + ToOwned> AsRef<T> for Cow<'_, T> {}
impl AsRef<Path> for Cow<'_, OsStr> {}
impl<B: ?Sized + ToOwned> Default for Cow<'_, B> where <B as ToOwned>::Owned: Default {}
impl<B: ?Sized + Debug + ToOwned> Debug for Cow<'_, B> where <B as ToOwned>::Owned: Debug {}
impl<B: ?Sized + Display + ToOwned> Display for Cow<'_, B> where <B as ToOwned>::Owned: Display {}
impl<B: ?Sized + ToOwned + Hash> Hash for Cow<'_, B> {}
impl<B: ?Sized + ToOwned + Eq> Eq for Cow<'_, B> {}
impl<B: ?Sized + ToOwned + Ord> Ord for Cow<'_, B> {}
impl<'a, B: ?Sized + ToOwned + PartialOrd> PartialOrd for Cow<'a, B> {}
impl<'a, 'b, B: ?Sized + ToOwned + PartialEq<C>, C: ?Sized + ToOwned> PartialEq<Cow<'b, C>> for Cow<'a, B> {}

// Text in one, and text that is not.
macro_rules! text_and_cow {
    ($($text:ty),+) => {$(
        impl PartialEq<$text> for Cow<'_, str> {}
        impl PartialEq<Cow<'_, str>> for $text {}
    )+};
}
text_and_cow!(str, &str, String);
impl<'a> Add<&'a str> for Cow<'a, str> { type Output = Cow<'a, str>; }
impl<'a> Add<Cow<'a, str>> for Cow<'a, str> { type Output = Cow<'a, str>; }
impl<'a> AddAssign<&'a str> for Cow<'a, str> {}
impl<'a> AddAssign<Cow<'a, str>> for Cow<'a, str> {}
impl<'a> From<&'a str> for Cow<'a, str> {}
impl<'a> From<&'a String> for Cow<'a, str> {}
impl<'a> From<String> for Cow<'a, str> {}
impl<'a> FromIterator<char> for Cow<'a, str> {}
impl<'a> FromIterator<&'a str> for Cow<'a, str> {}
impl<'a> FromIterator<String> for Cow<'a, str> {}
impl From<Cow<'_, str>> for String {}
impl From<Cow<'_, str>> for Box<str> {}
impl From<Cow<'_, str>> for Rc<str> {}
impl From<Cow<'_, str>> for Arc<str> {}
impl From<Cow<'_, str>> for Box<dyn Error> {}
impl<'a> FromIterator<Cow<'a, str>> for String {}
impl<'a> FromIterator<Cow<'a, str>> for Box<str> {}
impl<'a> Extend<Cow<'a, str>> for String {}

// A row in one, and a row that is not.
impl<T: PartialEq<U> + Clone, U> PartialEq<&[U]> for Cow<'_, [T]> {}
impl<T: PartialEq<U> + Clone, U> PartialEq<&mut [U]> for Cow<'_, [T]> {}
impl<T: PartialEq<U> + Clone, U> PartialEq<Vec<U>> for Cow<'_, [T]> {}
impl<T: PartialEq<U>, U: Clone> PartialEq<Cow<'_, [U]>> for &[T] {}
impl<T: PartialEq<U>, U: Clone> PartialEq<Cow<'_, [U]>> for &mut [T] {}
impl<T: PartialEq<U>, U: Clone> PartialEq<Cow<'_, [U]>> for Vec<T> {}
impl<'a, T: Clone> From<&'a [T]> for Cow<'a, [T]> {}
impl<'a, T: Clone, const N: usize> From<&'a [T; N]> for Cow<'a, [T]> {}
impl<'a, T: Clone> From<&'a Vec<T>> for Cow<'a, [T]> {}
impl<'a, T: Clone> From<Vec<T>> for Cow<'a, [T]> {}
impl<'a, T: Clone> FromIterator<T> for Cow<'a, [T]> {}
impl<T: Clone> From<Cow<'_, [T]>> for Vec<T> {}
impl<T: Clone> From<Cow<'_, [T]>> for Box<[T]> {}
impl<T: Clone> From<Cow<'_, [T]>> for Rc<[T]> {}
impl<T: Clone> From<Cow<'_, [T]>> for Arc<[T]> {}

// A path and what the system calls text, each in one.
macro_rules! named_and_cow {
    ($($lent:ty, $own:ty);+) => {$(
        impl<'a> From<&'a $lent> for Cow<'a, $lent> {}
        impl<'a> From<&'a $own> for Cow<'a, $lent> {}
        impl<'a> From<$own> for Cow<'a, $lent> {}
        impl From<Cow<'_, $lent>> for $own {}
        impl From<Cow<'_, $lent>> for Box<$lent> {}
        impl From<Cow<'_, $lent>> for Rc<$lent> {}
        impl From<Cow<'_, $lent>> for Arc<$lent> {}
    )+};
}
named_and_cow!(Path, PathBuf; OsStr, OsString);
impl<'a> FromIterator<Cow<'a, OsStr>> for OsString {}
impl<'a> Extend<Cow<'a, OsStr>> for OsString {}
macro_rules! paths_and_cows {
    ($($lent:ident: $($other:ty),+);+) => {$($(
        impl PartialEq<$other> for Cow<'_, $lent> {}
        impl PartialOrd<$other> for Cow<'_, $lent> {}
        impl PartialEq<Cow<'_, $lent>> for $other {}
        impl PartialOrd<Cow<'_, $lent>> for $other {}
    )+)+};
}
paths_and_cows!(
    Path: Path, &Path, PathBuf, OsStr, &OsStr, OsString;
    OsStr: Path, &Path, PathBuf, OsStr, &OsStr, OsString
);
