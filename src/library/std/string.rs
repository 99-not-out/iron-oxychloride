// std::string: a String, and what can be written out as one.

use crate::borrow::{Borrow, BorrowMut, Cow};
use crate::collections::TryReserveError;
use crate::convert::Infallible;
use crate::error::Error;
use crate::fmt::{self, Debug, Display, Write};
use crate::hash::Hash;
use crate::ops::{Add, AddAssign, Deref, DerefMut, Index, IndexMut, RangeBounds};
use crate::slice::SliceIndex;
use crate::str::{FromStr, Utf8Error};

#[lisp = "string"]
pub struct String;
#[lisp = "from-utf8-error"]
pub struct FromUtf8Error;
#[lisp = "from-utf16-error"]
pub struct FromUtf16Error;

impl FromUtf8Error {
    pub fn utf8_error(&self) -> Utf8Error;
    // the bytes that are not text
    #[lisp = "utf8-error-bytes"]
    pub fn as_bytes(&self) -> &[u8];
    #[lisp = "utf8-error-bytes"]
    pub fn into_bytes(self) -> Vec<u8>;
}

impl String {
    #[lisp = "new-string"]
    pub fn new() -> String;
    #[lisp = "new-string"]
    pub fn with_capacity(bytes: usize) -> String;
    #[lisp = "string-from-utf8"]
    pub fn from_utf8(bytes: Vec<u8>) -> Result<String, FromUtf8Error>;
    // (checked all the same)
    pub unsafe fn from_utf8_unchecked(bytes: Vec<u8>) -> String { String::from_utf8(bytes).unwrap() }
    #[lisp = "string-from-utf8-lossy"]
    pub fn from_utf8_lossy(bytes: &[u8]) -> Cow<'_, str>;

    #[lisp = "string-from-utf16"]
    pub fn from_utf16(units: &[u16]) -> Result<String, FromUtf16Error>;
    pub fn from_utf16_lossy(units: &[u16]) -> String;

    #[lisp = "str-len"]
    pub fn len(&self) -> usize;
    pub fn is_empty(&self) -> bool;
    pub fn as_str(&self) -> &str;
    pub fn as_mut_str(&mut self) -> &mut str;
    #[lisp = "str-bytes"]
    pub fn as_bytes(&self) -> &[u8];
    pub fn into_bytes(self) -> Vec<u8>;
    pub fn into_boxed_str(self) -> Box<str>;
    pub fn leak<'a>(self) -> &'a mut str;

    pub fn push(&mut self, c: char);
    #[lisp = "push-str"]
    pub fn push_str(&mut self, more: &str);
    pub fn pop(&mut self) -> Option<char>;
    #[lisp = "str-insert"]
    pub fn insert(&mut self, at: usize, c: char);
    #[lisp = "str-insert"]
    pub fn insert_str(&mut self, at: usize, more: &str);
    #[lisp = "str-remove"]
    pub fn remove(&mut self, at: usize) -> char;
    #[lisp = "str-replace-range"]
    pub fn replace_range<R: RangeBounds<usize>>(&mut self, range: R, with: &str);
    pub fn retain<F: FnMut(char) -> bool>(&mut self, keep: F);
    #[lisp = "str-truncate"]
    pub fn truncate(&mut self, bytes: usize);
    pub fn clear(&mut self);
    #[lisp = "str-drain"]
    pub fn drain<R: RangeBounds<usize>>(&mut self, range: R) -> Drain<'_>;
    #[lisp = "str-extend-within"]
    pub fn extend_from_within<R: RangeBounds<usize>>(&mut self, range: R);
    pub fn split_off(&mut self, at: usize) -> String {
        assert!(self.is_char_boundary(at));
        let rest = self[at..].to_string();
        self.truncate(at);
        rest
    }
    #[lisp = "string-capacity"]
    pub fn capacity(&self) -> usize;
    #[lisp = "vec-reserve"]
    pub fn reserve(&mut self, more: usize);
    #[lisp = "vec-reserve"]
    pub fn reserve_exact(&mut self, more: usize);
    #[lisp = "vec-try-reserve"]
    pub fn try_reserve(&mut self, more: usize) -> Result<(), TryReserveError>;
    #[lisp = "vec-try-reserve"]
    pub fn try_reserve_exact(&mut self, more: usize) -> Result<(), TryReserveError>;
    pub fn shrink_to(&mut self, least: usize);
    pub fn shrink_to_fit(&mut self);
}

pub trait ToString { fn to_string(&self) -> String; }
// (what can be shown is written out as text)
impl<T: ?Sized + Display> ToString for T {}

implement!(Display, Debug, Clone, Default, PartialEq, Eq, PartialOrd, Ord, Hash for String);
implement!(Display, Debug, Clone, PartialEq, Eq for FromUtf8Error);
implement!(Display, Debug for FromUtf16Error);
implement!(Error for FromUtf8Error, FromUtf16Error);

impl From<&str> for String {}
impl From<&mut str> for String {}
impl From<&String> for String {}
impl From<Box<str>> for String {}
impl From<char> for String {}
// (text is tried From bytes, which may not be text)
impl TryFrom<Vec<u8>> for String { type Error = FromUtf8Error; }
impl FromStr for String { type Err = Infallible; }
impl AsRef<str> for String {}
impl AsMut<str> for String {}
impl AsRef<[u8]> for String {}
impl Borrow<str> for String {}
impl BorrowMut<str> for String {}
impl Deref for String { type Target = str; }
impl DerefMut for String {}
impl<I: SliceIndex<str>> Index<I> for String { type Output = I::Output; }
impl<I: SliceIndex<str>> IndexMut<I> for String {}

// of chars and of pieces of text
macro_rules! text_of {
    ($($piece:ty),+) => {$(
        impl Extend<$piece> for String {}
        impl FromIterator<$piece> for String {}
    )+};
}
text_of!(char, &char, &str, String, Box<str>);

// with text that is not a String
either_way!(PartialEq; String, str);
either_way!(PartialEq; String, &str);

// text is added to a String, which is what comes of it
impl Add<&str> for String { type Output = String; }
impl AddAssign<&str> for String {}

iterators! {
    Drain<'a> of char;
}
unsupported! { type ParseError; }
