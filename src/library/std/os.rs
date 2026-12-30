// std::os: what one kind of system has and another has not. Here that is
// Unix, which is where SBCL runs this.

unsupported! { mod darwin, fd, macos, raw; }

pub mod unix {
    unsupported! { mod ffi, io, net, prelude, process, raw, thread; }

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
