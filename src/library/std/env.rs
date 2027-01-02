// std::env: what the program was started with and in.

use crate::error::Error;
use crate::ffi::{OsStr, OsString};
use crate::fmt::{Debug, Display};
use crate::io;
use crate::path::{Path, PathBuf};

#[lisp = "var-error"]
pub enum VarError {
    NotPresent,
    NotUnicode(OsString),
}

implement!(Display, Debug, Clone, PartialEq, Eq for VarError);
implement!(Error for VarError);

pub fn args() -> Args;
#[lisp = "env-var"]
pub fn var<K: AsRef<OsStr>>(key: K) -> Result<String, VarError>;
// (each is `unsafe` since Rust 2024: before it, called as any other)
#[safe_before_2024]
#[lisp = "env-set-var"]
pub unsafe fn set_var<K: AsRef<OsStr>, V: AsRef<OsStr>>(key: K, value: V);
#[safe_before_2024]
#[lisp = "env-remove-var"]
pub unsafe fn remove_var<K: AsRef<OsStr>>(key: K);
#[lisp = "current-dir"]
pub fn current_dir() -> io::Result<PathBuf>;
#[lisp = "temp-dir"]
pub fn temp_dir() -> PathBuf;

#[lisp = "env-var-os"]
pub fn var_os<K: AsRef<OsStr>>(key: K) -> Option<OsString>;
pub fn vars() -> Vars;
pub fn vars_os() -> VarsOs;
pub fn args_os() -> ArgsOs;
#[lisp = "current-exe"]
pub fn current_exe() -> io::Result<PathBuf>;
#[lisp = "set-current-dir"]
pub fn set_current_dir<P: AsRef<Path>>(path: P) -> io::Result<()>;

iterators! {
    Args<> of String;
    ArgsOs<> of OsString;
    Vars<> of (String, String);
    VarsOs<> of (OsString, OsString);
    SplitPaths<'a> of PathBuf;
}

// What the program was compiled for.
pub mod consts {
    pub const OS: &str;
    pub const ARCH: &str;
    pub const FAMILY: &str;
    // (the file of a program, and of a library that is loaded as it runs)
    pub const EXE_SUFFIX: &str;
    pub const EXE_EXTENSION: &str;
    pub const DLL_PREFIX: &str;
    pub const DLL_SUFFIX: &str;
    pub const DLL_EXTENSION: &str;
}

// The paths that a variable such as PATH has in it.
#[lisp = "join-paths-error"]
pub struct JoinPathsError;
implement!(Display, Debug, Error for JoinPathsError);
#[lisp = "split-paths"]
pub fn split_paths<T: ?Sized + AsRef<OsStr>>(unparsed: &T) -> SplitPaths<'_>;
#[lisp = "join-paths"]
pub fn join_paths<I: IntoIterator<Item = T>, T: AsRef<OsStr>>(paths: I) -> Result<OsString, JoinPathsError>;
#[lisp = "home-dir"]
pub fn home_dir() -> Option<PathBuf>;
