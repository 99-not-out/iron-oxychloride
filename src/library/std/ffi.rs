// std::ffi: the text of the system, which may not be a program's text.

use crate::borrow::{Borrow, Cow};
use crate::convert::Infallible;
use crate::fmt::{Debug, Write};
use crate::hash::Hash;
use crate::ops::{Deref, DerefMut, Index, IndexMut, RangeFull};
use crate::path::PathBuf;
use crate::str::FromStr;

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

#[core] #[unsupported] pub struct CStr;
#[core] #[unsupported] pub struct FromBytesUntilNulError;
#[core] #[unsupported] pub struct FromBytesWithNulError;
#[core] #[unsupported] pub struct VaList;
#[core] #[unsupported] pub struct c_char;
#[core] #[unsupported] pub struct c_double;
#[core] #[unsupported] pub struct c_float;
#[core] #[unsupported] pub struct c_int;
#[core] #[unsupported] pub struct c_long;
#[core] #[unsupported] pub struct c_longlong;
#[core] #[unsupported] pub struct c_schar;
#[core] #[unsupported] pub struct c_short;
#[core] #[unsupported] pub struct c_uchar;
#[core] #[unsupported] pub struct c_uint;
#[core] #[unsupported] pub struct c_ulong;
#[core] #[unsupported] pub struct c_ulonglong;
#[core] #[unsupported] pub struct c_ushort;
#[core] #[unsupported] pub struct c_void;
#[alloc] #[unsupported] pub struct CString;
#[alloc] #[unsupported] pub struct FromVecWithNulError;
#[alloc] #[unsupported] pub struct IntoStringError;
#[alloc] #[unsupported] pub struct NulError;

impl OsStr {
    #[lisp = "os-text"]
    pub fn new<S: ?Sized + AsRef<OsStr>>(text: &S) -> &OsStr;
    #[lisp = "str-len"]
    pub fn len(&self) -> usize;
    pub fn is_empty(&self) -> bool;
    #[lisp = "some"]
    pub fn to_str(&self) -> Option<&str>;
    // (all of it is text here, so there is nothing to lose)
    #[lisp = "make-cow-borrowed"]
    pub fn to_string_lossy(&self) -> Cow<'_, str>;
    #[lisp = "to-string"]
    pub fn to_os_string(&self) -> OsString;
    pub fn eq_ignore_ascii_case<S: AsRef<OsStr>>(&self, other: S) -> bool;
}
impl OsString {
    #[lisp = "new-string"]
    pub fn new() -> OsString;
    pub fn as_os_str(&self) -> &OsStr;
    #[lisp = "ok"]
    pub fn into_string(self) -> Result<String, OsString>;
    pub fn push<S: AsRef<OsStr>>(&mut self, more: S);
    pub fn clear(&mut self);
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
