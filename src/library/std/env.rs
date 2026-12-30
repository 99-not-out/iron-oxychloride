// std::env: what the program was started with and in.

use crate::error::Error;
use crate::ffi::{OsStr, OsString};
use crate::fmt::{Debug, Display};
use crate::io;
use crate::path::PathBuf;

#[lisp = "var-error"]
pub enum VarError {
    NotPresent,
    NotUnicode(OsString),
}

implement!(Display, Debug, Clone, PartialEq, Eq for VarError);
implement!(Error for VarError);

pub fn args() -> impl Iterator<Item = String>;
#[lisp = "env-var"]
pub fn var<K: AsRef<OsStr>>(key: K) -> Result<String, VarError>;
// (unsafe since Rust 2024: before it, called as any other)
#[lisp = "env-set-var"]
pub unsafe fn set_var<K: AsRef<OsStr>, V: AsRef<OsStr>>(key: K, value: V);
#[lisp = "env-remove-var"]
pub unsafe fn remove_var<K: AsRef<OsStr>>(key: K);
#[lisp = "current-dir"]
pub fn current_dir() -> io::Result<PathBuf>;
#[lisp = "temp-dir"]
pub fn temp_dir() -> PathBuf;

unsupported! {
    mod consts;
    type Args, ArgsOs, JoinPathsError, SplitPaths, Vars, VarsOs;
    fn args_os, current_exe, home_dir, join_paths, set_current_dir, split_paths, var_os, vars,
       vars_os;
}
