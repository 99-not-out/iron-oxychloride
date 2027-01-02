// std::path: the paths of files.

use crate::borrow::{Borrow, Cow};
use crate::convert::Infallible;
use crate::error::Error;
use crate::ffi::{OsStr, OsString};
use crate::fmt;
use crate::fmt::Debug;
use crate::fs::{Metadata, ReadDir};
use crate::hash::Hash;
use crate::io;
use crate::ops::{Deref, DerefMut};
use crate::rc::Rc;
use crate::str::FromStr;
use crate::sync::Arc;

#[lisp = "path"]
pub struct Path;
#[lisp = "path-buf"]
pub struct PathBuf;
// (what `display` gives: a path that can be shown)
#[lisp = "path-display"]
pub struct Display<'a>;
#[lisp = "strip-prefix-error"]
pub struct StripPrefixError;

// A piece of a path. (`Prefix` is one of Windows's, which no path has here.)
#[records = "component"]
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum Component<'a> {
    Prefix(PrefixComponent<'a>),
    RootDir,
    CurDir,
    ParentDir,
    Normal(&'a OsStr),
}
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct PrefixComponent<'a>(&'a OsStr);
// (what `components` gives: an iterator, as every iterator is here)
#[lisp = "iter"]
pub struct Components<'a>;

impl<'a> Component<'a> {
    #[lisp = "component-text"]
    pub fn as_os_str(self) -> &'a OsStr;
}
impl<'a> PrefixComponent<'a> {
    pub fn as_os_str(&self) -> &'a OsStr { self.0 }
}
impl<'a> Components<'a> {
    #[lisp = "components-left"]
    pub fn as_path(&self) -> &'a Path;
}

impl Path {
    #[lisp = "as-fs-path"]
    pub fn new<S: ?Sized + AsRef<OsStr>>(text: &S) -> &Path;
    pub fn as_os_str(&self) -> &OsStr;
    #[lisp = "os-to-str"]
    pub fn to_str(&self) -> Option<&str>;
    #[lisp = "os-to-string-lossy"]
    pub fn to_string_lossy(&self) -> Cow<'_, str>;
    #[lisp = "fs-path-from"]
    pub fn to_path_buf(&self) -> PathBuf;
    pub fn display(&self) -> Display<'_>;

    // its parts
    #[lisp = "fs-path-parent"]
    pub fn parent(&self) -> Option<&Path>;
    #[lisp = "fs-path-file-name"]
    pub fn file_name(&self) -> Option<&OsStr>;
    #[lisp = "fs-path-file-stem"]
    pub fn file_stem(&self) -> Option<&OsStr>;
    #[lisp = "fs-path-extension"]
    pub fn extension(&self) -> Option<&OsStr>;
    #[lisp = "fs-path-component-iter"]
    pub fn components(&self) -> Components<'_>;
    #[lisp = "fs-path-iter"]
    pub fn iter(&self) -> impl Iterator<Item = &OsStr>;
    #[lisp = "fs-path-ancestors"]
    pub fn ancestors(&self) -> impl Iterator<Item = &Path>;
    #[lisp = "fs-path-absolute-p"]
    pub fn is_absolute(&self) -> bool;
    #[lisp = "fs-path-absolute-p"]
    pub fn has_root(&self) -> bool;
    pub fn is_relative(&self) -> bool;
    #[lisp = "fs-path-starts-with"]
    pub fn starts_with<P: AsRef<Path>>(&self, base: P) -> bool;
    #[lisp = "fs-path-ends-with"]
    pub fn ends_with<P: AsRef<Path>>(&self, end: P) -> bool;
    #[lisp = "fs-path-strip-prefix"]
    pub fn strip_prefix<P: AsRef<Path>>(&self, base: P) -> Result<&Path, StripPrefixError>;

    // another, made from it
    #[lisp = "fs-path-join"]
    pub fn join<P: AsRef<Path>>(&self, more: P) -> PathBuf;
    #[lisp = "fs-path-with-file-name"]
    pub fn with_file_name<S: AsRef<OsStr>>(&self, name: S) -> PathBuf;
    #[lisp = "fs-path-with-extension"]
    pub fn with_extension<S: AsRef<OsStr>>(&self, extension: S) -> PathBuf;

    // what is found out from the disk
    #[lisp = "path-exists-p"]
    pub fn exists(&self) -> bool;
    #[lisp = "fs-exists"]
    pub fn try_exists(&self) -> io::Result<bool>;
    pub fn is_file(&self) -> bool;
    pub fn is_dir(&self) -> bool;
    pub fn is_symlink(&self) -> bool;
    #[lisp = "fs-metadata"]
    pub fn metadata(&self) -> io::Result<Metadata>;
    #[lisp = "fs-symlink-metadata"]
    pub fn symlink_metadata(&self) -> io::Result<Metadata>;
    #[lisp = "fs-read-dir"]
    pub fn read_dir(&self) -> io::Result<ReadDir>;
    #[lisp = "fs-canonicalize"]
    pub fn canonicalize(&self) -> io::Result<PathBuf>;
    #[lisp = "fs-read-link"]
    pub fn read_link(&self) -> io::Result<PathBuf>;
}
impl PathBuf {
    pub fn new() -> PathBuf;
    pub fn as_path(&self) -> &Path;
    pub fn into_os_string(self) -> OsString;
    #[lisp = "fs-path-push"]
    pub fn push<P: AsRef<Path>>(&mut self, more: P);
    #[lisp = "fs-path-pop"]
    pub fn pop(&mut self) -> bool;
    #[lisp = "fs-path-set-file-name"]
    pub fn set_file_name<S: AsRef<OsStr>>(&mut self, name: S);
    #[lisp = "fs-path-set-extension"]
    pub fn set_extension<S: AsRef<OsStr>>(&mut self, extension: S) -> bool;
    pub fn clear(&mut self);
    pub fn into_boxed_path(self) -> Box<Path> { Box::from(self) }
}
// (Rust has this one in the impl of Path, with a `self: Box<Self>`)
impl Box<Path> {
    pub fn into_path_buf(self) -> PathBuf { PathBuf::from(self) }
}

implement!(Debug, PartialEq, Eq, PartialOrd, Ord, Hash for Path);
implement!(Debug, Clone, Default, PartialEq, Eq, PartialOrd, Ord, Hash for PathBuf);
impl fmt::Display for Display {}
impl Debug for Display {}
impl fmt::Display for StripPrefixError {}
implement!(Debug, Clone, PartialEq, Eq for StripPrefixError);
implement!(Error for StripPrefixError);

impl ToOwned for Path { type Owned = PathBuf; }
impl<T: ?Sized + AsRef<OsStr>> From<&T> for PathBuf {}
impl From<String> for PathBuf {}
impl From<OsString> for PathBuf {}
impl FromStr for PathBuf { type Err = Infallible; }
impl From<Box<Path>> for PathBuf {}
impl Clone for Box<Path> {}
macro_rules! holders_of_a_path {
    ($($holder:ident),+) => {$(
        impl From<&Path> for $holder<Path> {}
        impl From<&mut Path> for $holder<Path> {}
        impl From<PathBuf> for $holder<Path> {}
    )+};
}
holders_of_a_path!(Box, Rc, Arc);
impl Borrow<Path> for PathBuf {}
impl Deref for PathBuf { type Target = Path; }
impl DerefMut for PathBuf {}
// (a path, of its parts)
impl<P: AsRef<Path>> Extend<P> for PathBuf {}
impl<P: AsRef<Path>> FromIterator<P> for PathBuf {}

// what can be read as a path, and as the text of the system
macro_rules! as_a_path {
    ($($text:ty),+) => {$(
        impl AsRef<OsStr> for $text {}
        impl AsRef<Path> for $text {}
    )+};
}
as_a_path!(str, String, OsStr, OsString, Path, PathBuf, Component<'_>);

// paths, with each other and with the text of the system: equal, and in order
either_way!(PartialEq, PartialOrd; PathBuf, Path);
either_way!(PartialEq, PartialOrd; PathBuf, &Path);
either_way!(PartialEq, PartialOrd; PathBuf, OsStr);
either_way!(PartialEq, PartialOrd; PathBuf, &OsStr);
either_way!(PartialEq, PartialOrd; PathBuf, OsString);
either_way!(PartialEq, PartialOrd; Path, OsStr);
either_way!(PartialEq, PartialOrd; Path, &OsStr);
either_way!(PartialEq, PartialOrd; Path, OsString);
either_way!(PartialEq, PartialOrd; &Path, OsStr);
either_way!(PartialEq, PartialOrd; &Path, OsString);

// and with a program's text: equal, but in no order
either_way!(PartialEq; PathBuf, str);
either_way!(PartialEq; PathBuf, String);
either_way!(PartialEq; Path, str);
either_way!(PartialEq; Path, String);

#[lisp = "path-separator-p"]
pub fn is_separator(c: char) -> bool;
#[lisp = "fs-path-absolute"]
pub fn absolute<P: AsRef<Path>>(path: P) -> io::Result<PathBuf>;
pub const MAIN_SEPARATOR: char;
pub const MAIN_SEPARATOR_STR: &str;

unsupported! { type Ancestors, Iter, Prefix; }
