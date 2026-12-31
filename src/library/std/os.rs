// std::os: what one kind of system has and another has not. Here that is
// Unix, which is where SBCL runs this.

unsupported! { mod darwin, fd, macos, raw; }

pub mod unix {
    unsupported! { mod io, net, prelude, process, raw, thread; }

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
        use crate::io;
        use crate::path::Path;

        #[lisp = "fs-symlink"]
        pub fn symlink<P: AsRef<Path>, Q: AsRef<Path>>(original: P, link: Q) -> io::Result<()>;

        unsupported! {
            trait DirBuilderExt, DirEntryExt, FileExt, FileTypeExt, MetadataExt, OpenOptionsExt,
                  PermissionsExt;
            fn chown, chroot, fchown, lchown;
        }
    }
}
