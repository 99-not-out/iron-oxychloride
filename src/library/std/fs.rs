// std::fs: files and directories.

use crate::ffi::OsString;
use crate::fmt::Debug;
use crate::hash::Hash;
use crate::io::{self, Read, Seek, Write};
use crate::path::{Path, PathBuf};
use crate::sync::Arc;
use crate::time::SystemTime;

#[lisp = "file"]
pub struct File;
#[lisp = "open-options"]
pub struct OpenOptions;
#[lisp = "metadata"]
pub struct Metadata;
#[lisp = "file-type"]
pub struct FileType;
#[lisp = "dir-entry"]
pub struct DirEntry;
// (what `read_dir` gives: an iterator, as every iterator is here)
#[lisp = "iter"]
pub struct ReadDir;

impl File {
    #[lisp = "file-open"]
    pub fn open<P: AsRef<Path>>(path: P) -> io::Result<File>;
    #[lisp = "file-create"]
    pub fn create<P: AsRef<Path>>(path: P) -> io::Result<File>;
    #[lisp = "file-create-new"]
    pub fn create_new<P: AsRef<Path>>(path: P) -> io::Result<File>;
    #[lisp = "make-open-options"]
    pub fn options() -> OpenOptions;
    #[lisp = "file-metadata"]
    pub fn metadata(&self) -> io::Result<Metadata>;
    #[lisp = "file-set-len"]
    pub fn set_len(&self, len: u64) -> io::Result<()>;
    #[lisp = "file-sync"]
    pub fn sync_all(&self) -> io::Result<()>;
    #[lisp = "file-sync"]
    pub fn sync_data(&self) -> io::Result<()>;
    #[lisp = "fd-duplicate"]
    pub fn try_clone(&self) -> io::Result<File>;
}
impl OpenOptions {
    #[lisp = "make-open-options"]
    pub fn new() -> OpenOptions;
    // each gives the options back, to say more of
    pub fn read(&mut self, on: bool) -> &mut OpenOptions;
    pub fn write(&mut self, on: bool) -> &mut OpenOptions;
    pub fn append(&mut self, on: bool) -> &mut OpenOptions;
    pub fn truncate(&mut self, on: bool) -> &mut OpenOptions;
    pub fn create(&mut self, on: bool) -> &mut OpenOptions;
    pub fn create_new(&mut self, on: bool) -> &mut OpenOptions;
    #[lisp = "open-options-open"]
    pub fn open<P: AsRef<Path>>(&self, path: P) -> io::Result<File>;
}
impl Metadata {
    pub fn is_file(&self) -> bool;
    pub fn is_dir(&self) -> bool;
    pub fn is_symlink(&self) -> bool;
    #[lisp = "fs-meta-size"]
    pub fn len(&self) -> u64;
    #[lisp = "fs-meta-file-type"]
    pub fn file_type(&self) -> FileType;
    // (an Err where the system does not keep that time)
    pub fn modified(&self) -> io::Result<SystemTime>;
    pub fn accessed(&self) -> io::Result<SystemTime>;
    pub fn created(&self) -> io::Result<SystemTime>;
}
impl FileType {
    #[lisp = "file-type-file-p"]
    pub fn is_file(&self) -> bool;
    #[lisp = "file-type-dir-p"]
    pub fn is_dir(&self) -> bool;
    #[lisp = "file-type-symlink-p"]
    pub fn is_symlink(&self) -> bool;
}
impl DirEntry {
    #[lisp = "dir-entry-path"]
    pub fn path(&self) -> PathBuf;
    pub fn file_name(&self) -> OsString;
    // (neither follows a symbolic link: an entry that is one says so)
    pub fn metadata(&self) -> io::Result<Metadata>;
    pub fn file_type(&self) -> io::Result<FileType>;
}

implement!(Debug for File, DirEntry);
implement!(Debug, Clone for OpenOptions, Metadata);
implement!(Debug, Clone, Copy, PartialEq, Eq, Hash for FileType);
implement!(Read for File, &File, Arc<File>);
implement!(Write for File, &File, Arc<File>);
implement!(Seek for File, &File);

#[lisp = "fs-read"]
pub fn read<P: AsRef<Path>>(path: P) -> io::Result<Vec<u8>>;
#[lisp = "fs-read-to-string"]
pub fn read_to_string<P: AsRef<Path>>(path: P) -> io::Result<String>;
#[lisp = "fs-write"]
pub fn write<P: AsRef<Path>, C: AsRef<[u8]>>(path: P, contents: C) -> io::Result<()>;
#[lisp = "fs-copy"]
pub fn copy<P: AsRef<Path>, Q: AsRef<Path>>(from: P, to: Q) -> io::Result<u64>;
#[lisp = "fs-rename"]
pub fn rename<P: AsRef<Path>, Q: AsRef<Path>>(from: P, to: Q) -> io::Result<()>;
#[lisp = "fs-hard-link"]
pub fn hard_link<P: AsRef<Path>, Q: AsRef<Path>>(original: P, link: Q) -> io::Result<()>;
#[lisp = "fs-remove-file"]
pub fn remove_file<P: AsRef<Path>>(path: P) -> io::Result<()>;
#[lisp = "fs-remove-dir"]
pub fn remove_dir<P: AsRef<Path>>(path: P) -> io::Result<()>;
#[lisp = "fs-remove-dir-all"]
pub fn remove_dir_all<P: AsRef<Path>>(path: P) -> io::Result<()>;
#[lisp = "fs-create-dir"]
pub fn create_dir<P: AsRef<Path>>(path: P) -> io::Result<()>;
#[lisp = "fs-create-dir-all"]
pub fn create_dir_all<P: AsRef<Path>>(path: P) -> io::Result<()>;
#[lisp = "fs-metadata"]
pub fn metadata<P: AsRef<Path>>(path: P) -> io::Result<Metadata>;
#[lisp = "fs-symlink-metadata"]
pub fn symlink_metadata<P: AsRef<Path>>(path: P) -> io::Result<Metadata>;
#[lisp = "fs-read-dir"]
pub fn read_dir<P: AsRef<Path>>(path: P) -> io::Result<ReadDir>;
#[lisp = "fs-read-link"]
pub fn read_link<P: AsRef<Path>>(path: P) -> io::Result<PathBuf>;
#[lisp = "fs-canonicalize"]
pub fn canonicalize<P: AsRef<Path>>(path: P) -> io::Result<PathBuf>;
#[lisp = "fs-exists"]
pub fn exists<P: AsRef<Path>>(path: P) -> io::Result<bool>;

unsupported! {
    type DirBuilder, FileTimes, Permissions, TryLockError;
    fn set_permissions, set_times, set_times_nofollow, soft_link;
}
