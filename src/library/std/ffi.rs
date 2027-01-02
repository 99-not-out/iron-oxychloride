// std::ffi: the text of the system, which may not be a program's text.

use crate::borrow::{Borrow, Cow};
use crate::convert::Infallible;
use crate::error::Error;
use crate::fmt::{Debug, Display, Write};
use crate::hash::Hash;
use crate::ops::{Deref, DerefMut, Index, IndexMut, RangeFull};
use crate::path::PathBuf;
use crate::rc::Rc;
use crate::str::{from_utf8, FromStr, Utf8Error};
use crate::sync::Arc;

// (`core` and `alloc` have a module of this name, for the text and the types
// of C; the two types that are made here are `std`'s alone)
#[std]
#[lisp = "os-str"]
pub struct OsStr;
#[std]
#[lisp = "os-string"]
pub struct OsString;

#[unsupported] pub mod os_str {}
#[core] #[alloc] #[unsupported] pub mod c_str {}

#[core] #[unsupported] pub struct VaList;
// (the numbers of C, as they are on the systems that this runs on)
#[cfg(any(target_vendor = "apple", target_arch = "x86_64"))]
#[core] pub type c_char = i8;
#[cfg(not(any(target_vendor = "apple", target_arch = "x86_64")))]
#[core] pub type c_char = u8;
#[core] pub type c_schar = i8;
#[core] pub type c_uchar = u8;
#[core] pub type c_short = i16;
#[core] pub type c_ushort = u16;
#[core] pub type c_int = i32;
#[core] pub type c_uint = u32;
#[core] pub type c_long = i64;
#[core] pub type c_ulong = u64;
#[core] pub type c_longlong = i64;
#[core] pub type c_ulonglong = u64;
#[core] pub type c_float = f32;
#[core] pub type c_double = f64;
// Text for C: bytes that are not 0, and the 0 that ends them.
#[core]
#[lisp = "c-str"]
pub struct CStr;
#[core]
#[lisp = "from-bytes-until-nul-error"]
pub struct FromBytesUntilNulError;
// (in Rust an enum: docs/known-gaps.md)
#[core]
#[lisp = "from-bytes-with-nul-error"]
pub struct FromBytesWithNulError;
#[alloc]
#[lisp = "c-string"]
pub struct CString;
#[alloc]
#[lisp = "nul-error"]
pub struct NulError;
#[alloc]
#[lisp = "into-string-error"]
pub struct IntoStringError;
// (what a pointer to is to what C has no name for)
#[core] pub enum c_void {}
#[alloc] #[unsupported] pub struct FromVecWithNulError;

impl OsStr {
    #[lisp = "os-text"]
    pub fn new<S: ?Sized + AsRef<OsStr>>(text: &S) -> &OsStr;
    #[lisp = "os-len"]
    pub fn len(&self) -> usize;
    pub fn is_empty(&self) -> bool;
    #[lisp = "os-to-str"]
    pub fn to_str(&self) -> Option<&str>;
    #[lisp = "os-to-string-lossy"]
    pub fn to_string_lossy(&self) -> Cow<'_, str>;
    #[lisp = "to-string"]
    pub fn to_os_string(&self) -> OsString;
    pub fn eq_ignore_ascii_case<S: AsRef<OsStr>>(&self, other: S) -> bool;
    // (Rust keeps to itself what they are where the text is no Unicode: on
    // Unix, the bytes that the system has)
    #[lisp = "os-bytes"]
    pub fn as_encoded_bytes(&self) -> &[u8];
    #[lisp = "os-from-bytes"]
    pub unsafe fn from_encoded_bytes_unchecked(bytes: &[u8]) -> &OsStr;
}
impl OsString {
    #[lisp = "new-string"]
    pub fn new() -> OsString;
    pub fn as_os_str(&self) -> &OsStr;
    #[lisp = "os-into-string"]
    pub fn into_string(self) -> Result<String, OsString>;
    pub fn push<S: AsRef<OsStr>>(&mut self, more: S);
    pub fn clear(&mut self);
    pub fn into_boxed_os_str(self) -> Box<OsStr> { Box::from(self) }
    pub fn into_encoded_bytes(self) -> Vec<u8> { self.as_encoded_bytes().to_vec() }
    #[lisp = "os-from-bytes"]
    pub unsafe fn from_encoded_bytes_unchecked(bytes: Vec<u8>) -> OsString;
}
// (Rust has this one in the impl of OsStr, with a `self: Box<Self>`)
impl Box<OsStr> {
    pub fn into_os_string(self) -> OsString { OsString::from(self) }
}

implement!(Debug, PartialEq, Eq, PartialOrd, Ord, Hash for OsStr);
implement!(Debug, Clone, Default, PartialEq, Eq, PartialOrd, Ord, Hash for OsString);
impl Default for &OsStr {}
impl Write for OsString {}
impl ToOwned for OsStr { type Owned = OsString; }

impl<T: ?Sized + AsRef<OsStr>> From<&T> for OsString {}
impl From<String> for OsString {}
impl From<PathBuf> for OsString {}
impl FromStr for OsString { type Err = Infallible; }
impl From<Box<OsStr>> for OsString {}
impl Clone for Box<OsStr> {}
impl Default for Box<OsStr> {}
macro_rules! holders_of_os_text {
    ($($holder:ident),+) => {$(
        impl From<&OsStr> for $holder<OsStr> {}
        impl From<&mut OsStr> for $holder<OsStr> {}
        impl From<OsString> for $holder<OsStr> {}
    )+};
}
holders_of_os_text!(Box, Rc, Arc);
impl Borrow<OsStr> for OsString {}
impl Deref for OsString { type Target = OsStr; }
impl DerefMut for OsString {}
impl Extend<OsString> for OsString {}
impl Extend<&OsStr> for OsString {}
impl FromIterator<OsString> for OsString {}
impl FromIterator<&OsStr> for OsString {}
// (the whole of an OsString, and no part of it)
impl Index<RangeFull> for OsString { type Output = OsStr; }
impl IndexMut<RangeFull> for OsString {}

// with each other, equal and in order; and with a program's text
either_way!(PartialEq, PartialOrd; OsString, OsStr);
either_way!(PartialEq, PartialOrd; OsString, &OsStr);
either_way!(PartialEq; OsString, str);
either_way!(PartialEq; OsString, &str);
either_way!(PartialEq; OsStr, str);
impl PartialOrd<str> for OsStr {}
impl PartialOrd<str> for OsString {}

// ------------------------------------------------------------------
// Text for C. (No pointer to it is to be had: there is no C here.)

impl CStr {
    #[lisp = "c-text-checked"]
    pub fn from_bytes_with_nul(bytes: &[u8]) -> Result<&CStr, FromBytesWithNulError>;
    #[lisp = "c-text-until"]
    pub fn from_bytes_until_nul(bytes: &[u8]) -> Result<&CStr, FromBytesUntilNulError>;
    pub unsafe fn from_bytes_with_nul_unchecked(bytes: &[u8]) -> &CStr;
    pub fn to_bytes_with_nul(&self) -> &[u8];
    pub fn to_bytes(&self) -> &[u8] {
        let all = self.to_bytes_with_nul();
        &all[..all.len() - 1]
    }
    pub fn count_bytes(&self) -> usize { self.to_bytes_with_nul().len() - 1 }
    pub fn is_empty(&self) -> bool { self.count_bytes() == 0 }
    pub fn to_str(&self) -> Result<&str, Utf8Error> { from_utf8(self.to_bytes()) }
    pub fn to_string_lossy(&self) -> Cow<'_, str> { String::from_utf8_lossy(self.to_bytes()) }
}
#[lisp = "c-text-of"]
fn c_text_of(bytes: Vec<u8>) -> Result<CString, NulError>;
impl CString {
    pub fn new<T: Into<Vec<u8>>>(text: T) -> Result<CString, NulError> { c_text_of(text.into()) }
    #[lisp = "c-text-made"]
    pub unsafe fn from_vec_unchecked(bytes: Vec<u8>) -> CString;
    pub fn as_c_str(&self) -> &CStr;
    pub fn as_bytes(&self) -> &[u8] { self.as_c_str().to_bytes() }
    pub fn as_bytes_with_nul(&self) -> &[u8];
    pub fn into_bytes(self) -> Vec<u8> { self.as_bytes().to_vec() }
    pub fn into_bytes_with_nul(self) -> Vec<u8> { self.as_bytes_with_nul().to_vec() }
}
#[lisp = "c-text-not-text"]
fn not_text(own: CString, error: Utf8Error) -> IntoStringError;
impl CString {
    pub fn into_string(self) -> Result<String, IntoStringError> {
        match self.to_str() {
            Ok(text) => Ok(text.to_string()),
            Err(error) => Err(not_text(self.clone(), error)),
        }
    }
    pub fn into_boxed_c_str(self) -> Box<CStr> { Box::from(self) }
}
impl IntoStringError {
    #[lisp = "c-text-error-bytes"]
    pub fn into_cstring(self) -> CString;
    #[lisp = "c-text-error-position"]
    pub fn utf8_error(&self) -> Utf8Error;
}
impl NulError {
    #[lisp = "c-text-error-position"]
    pub fn nul_position(&self) -> usize;
    #[lisp = "c-text-error-bytes"]
    pub fn into_vec(self) -> Vec<u8>;
}

implement!(Debug, PartialEq, Eq, PartialOrd, Ord, Hash for CStr);
implement!(Debug, Clone, Default, PartialEq, Eq, PartialOrd, Ord, Hash for CString);
impl Default for &CStr {}
impl ToOwned for CStr { type Owned = CString; }
impl From<&CStr> for CString {}
impl Borrow<CStr> for CString {}
impl AsRef<CStr> for CStr {}
impl AsRef<CStr> for CString {}
impl Deref for CString { type Target = CStr; }
either_way!(PartialEq; CString, CStr);
either_way!(PartialEq; CString, &CStr);
implement!(Debug, Clone, PartialEq, Eq, Display, Error for NulError, FromBytesWithNulError,
           FromBytesUntilNulError, IntoStringError);
implement!(Copy for FromBytesWithNulError, FromBytesUntilNulError);
impl From<Box<CStr>> for CString {}
impl Clone for Box<CStr> {}
impl Default for Box<CStr> {}
macro_rules! holders_of_c_text {
    ($($holder:ident),+) => {$(
        impl From<&CStr> for $holder<CStr> {}
        impl From<CString> for $holder<CStr> {}
    )+};
}
holders_of_c_text!(Box, Rc, Arc);
