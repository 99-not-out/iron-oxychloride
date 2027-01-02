// std::os: what one kind of system has and another has not. Here that is
// Unix, which is where SBCL runs this.

unsupported! { mod darwin, macos, raw; }

// The number that the system has for what is open: whoever has an OwnedFd
// shuts it, and a BorrowedFd is of what someone else has.
pub mod fd {
    use crate::fmt::Debug;
    use crate::fs::File;
    use crate::io::{self, PipeReader, PipeWriter, Stderr, StderrLock, Stdin, StdinLock, Stdout, StdoutLock};
    use crate::net::{TcpListener, TcpStream};
    use crate::process::{ChildStderr, ChildStdin, ChildStdout};
    use crate::rc::Rc;
    use crate::sync::Arc;

    pub type RawFd = i32;
    #[lisp = "owned-fd"]
    pub struct OwnedFd;
    #[lisp = "borrowed-fd"]
    pub struct BorrowedFd<'fd>;

    pub trait AsFd {
        fn as_fd(&self) -> BorrowedFd<'_>;
    }
    pub trait AsRawFd {
        #[lisp = "raw-fd"]
        fn as_raw_fd(&self) -> RawFd;
    }
    pub trait FromRawFd {
        unsafe fn from_raw_fd(fd: RawFd) -> Self;
    }
    pub trait IntoRawFd {
        #[lisp = "file-into-fd"]
        fn into_raw_fd(self) -> RawFd;
    }

    impl OwnedFd {
        #[lisp = "fd-duplicate"]
        pub fn try_clone(&self) -> io::Result<OwnedFd>;
    }
    impl BorrowedFd<'_> {
        #[lisp = "fd-duplicate"]
        pub fn try_clone_to_owned(&self) -> io::Result<OwnedFd>;
        pub unsafe fn borrow_raw(fd: RawFd) -> Self;
    }

    implement!(Debug for OwnedFd, BorrowedFd<'_>);
    implement!(Clone, Copy for BorrowedFd<'_>);
    implement!(AsFd for File, Stdin, StdinLock<'_>, Stdout, StdoutLock<'_>, Stderr, StderrLock<'_>,
               TcpStream, TcpListener, ChildStdin, ChildStdout, ChildStderr, PipeReader, PipeWriter,
               OwnedFd, BorrowedFd<'_>);
    implement!(AsRawFd for File, Stdin, StdinLock<'_>, Stdout, StdoutLock<'_>, Stderr, StderrLock<'_>,
               TcpStream, TcpListener, ChildStdin, ChildStdout, ChildStderr, PipeReader, PipeWriter,
               OwnedFd, BorrowedFd<'_>, i32);
    implement!(FromRawFd for File, PipeReader, PipeWriter, OwnedFd, i32);
    implement!(IntoRawFd for File, ChildStdin, ChildStdout, ChildStderr, PipeReader, PipeWriter, OwnedFd, i32);
    // (and what leads to one that has a descriptor has that)
    impl<T: AsFd + ?Sized> AsFd for &T { fn as_fd(&self) -> BorrowedFd<'_> { T::as_fd(self) } }
    impl<T: AsFd + ?Sized> AsFd for &mut T { fn as_fd(&self) -> BorrowedFd<'_> { T::as_fd(self) } }
    impl<T: AsFd + ?Sized> AsFd for Box<T> { fn as_fd(&self) -> BorrowedFd<'_> { T::as_fd(self) } }
    impl<T: AsFd + ?Sized> AsFd for Rc<T> { fn as_fd(&self) -> BorrowedFd<'_> { T::as_fd(self) } }
    impl<T: AsFd + ?Sized> AsFd for Arc<T> { fn as_fd(&self) -> BorrowedFd<'_> { T::as_fd(self) } }
    impl<T: AsRawFd> AsRawFd for Box<T> { fn as_raw_fd(&self) -> RawFd { T::as_raw_fd(self) } }
    impl<T: AsRawFd> AsRawFd for Rc<T> { fn as_raw_fd(&self) -> RawFd { T::as_raw_fd(self) } }
    impl<T: AsRawFd> AsRawFd for Arc<T> { fn as_raw_fd(&self) -> RawFd { T::as_raw_fd(self) } }
    #[lisp = "identity"] impl From<File> for OwnedFd {}
    #[lisp = "identity"] impl From<OwnedFd> for File {}
    #[lisp = "identity"] impl From<PipeReader> for OwnedFd {}
    #[lisp = "identity"] impl From<PipeWriter> for OwnedFd {}
    #[lisp = "identity"] impl From<OwnedFd> for PipeReader {}
    #[lisp = "identity"] impl From<OwnedFd> for PipeWriter {}
    #[lisp = "file-from-pipe"] impl From<ChildStdin> for OwnedFd {}
    #[lisp = "file-from-pipe"] impl From<ChildStdout> for OwnedFd {}
    #[lisp = "file-from-pipe"] impl From<ChildStderr> for OwnedFd {}
}

pub mod unix {
    unsupported! { mod net, prelude, process, raw, thread; }

    pub mod io { pub use crate::os::fd::*; }

    // The bytes that text of the system's is of.
    pub mod ffi {
        use crate::ffi::{OsStr, OsString};

        pub trait OsStrExt {
            #[lisp = "os-from-bytes"]
            fn from_bytes(bytes: &[u8]) -> &Self;
            #[lisp = "os-bytes"]
            fn as_bytes(&self) -> &[u8];
        }
        pub trait OsStringExt {
            #[lisp = "os-from-bytes"]
            fn from_vec(bytes: Vec<u8>) -> Self;
            fn into_vec(self) -> Vec<u8>;
        }
        impl OsStrExt for OsStr {}
        impl OsStringExt for OsString {}
    }

    pub mod fs {
        use crate::fs::{DirEntry, FileType, Metadata};
        use crate::io;
        use crate::path::Path;

        // What the system has of a file, as it has it.
        pub trait MetadataExt {
            #[lisp = "fs-meta-dev"] fn dev(&self) -> u64;
            #[lisp = "fs-meta-ino"] fn ino(&self) -> u64;
            #[lisp = "fs-meta-mode"] fn mode(&self) -> u32;
            #[lisp = "fs-meta-nlink"] fn nlink(&self) -> u64;
            #[lisp = "fs-meta-uid"] fn uid(&self) -> u32;
            #[lisp = "fs-meta-gid"] fn gid(&self) -> u32;
            #[lisp = "fs-meta-rdev"] fn rdev(&self) -> u64;
            #[lisp = "fs-meta-size"] fn size(&self) -> u64;
            fn atime(&self) -> i64;
            fn atime_nsec(&self) -> i64;
            fn mtime(&self) -> i64;
            fn mtime_nsec(&self) -> i64;
            fn ctime(&self) -> i64;
            fn ctime_nsec(&self) -> i64;
            #[lisp = "fs-meta-blksize"] fn blksize(&self) -> u64;
            #[lisp = "fs-meta-blocks"] fn blocks(&self) -> u64;
        }
        pub trait FileTypeExt {
            fn is_block_device(&self) -> bool;
            fn is_char_device(&self) -> bool;
            fn is_fifo(&self) -> bool;
            fn is_socket(&self) -> bool;
        }
        pub trait DirEntryExt {
            fn ino(&self) -> u64;
        }
        impl MetadataExt for Metadata {}
        impl FileTypeExt for FileType {}
        impl DirEntryExt for DirEntry {}

        #[lisp = "fs-symlink"]
        pub fn symlink<P: AsRef<Path>, Q: AsRef<Path>>(original: P, link: Q) -> io::Result<()>;

        unsupported! {
            trait DirBuilderExt, FileExt, OpenOptionsExt, PermissionsExt;
            fn chown, chroot, fchown, lchown;
        }
    }
}
