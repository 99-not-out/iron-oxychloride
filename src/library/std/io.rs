// std::io: reading and writing.

use crate::collections::TryReserveError;
use crate::error;
use crate::fmt::{Arguments, Debug, Display};
use crate::fs::File;
use crate::hash::Hash;
use crate::mem;
use crate::ops::{Deref, DerefMut};
use crate::os::fd::{BorrowedFd, OwnedFd};
use crate::result;
use crate::sync::Arc;

pub trait Read {
    #[lisp = "io-read"]
    fn read(&mut self, buf: &mut [u8]) -> Result<usize>;
    #[provided] #[lisp = "io-read-exact"]
    fn read_exact(&mut self, buf: &mut [u8]) -> Result<()>;
    #[provided] #[lisp = "io-read-to-end"]
    fn read_to_end(&mut self, buf: &mut Vec<u8>) -> Result<usize>;
    #[provided] #[lisp = "io-read-to-string"]
    fn read_to_string(&mut self, buf: &mut String) -> Result<usize>;
    #[provided] #[lisp = "io-read-vectored"]
    fn read_vectored(&mut self, rows: &mut [IoSliceMut<'_>]) -> Result<usize>;
    #[provided]
    fn bytes(self) -> impl Iterator<Item = Result<u8>> where Self: Sized;
    #[provided]
    fn by_ref(&mut self) -> &mut Self where Self: Sized;
    #[provided]
    fn take(self, limit: u64) -> Take<Self> where Self: Sized;
    #[provided]
    fn chain<R: Read>(self, next: R) -> Chain<Self, R> where Self: Sized;
}
pub trait BufRead: Read {
    #[lisp = "io-fill-buf"]
    fn fill_buf(&mut self) -> Result<&[u8]>;
    #[lisp = "io-consume"]
    fn consume(&mut self, amount: usize);
    #[provided] #[lisp = "io-read-line"]
    fn read_line(&mut self, buf: &mut String) -> Result<usize>;
    #[provided] #[lisp = "io-read-until"]
    fn read_until(&mut self, end: u8, buf: &mut Vec<u8>) -> Result<usize>;
    #[provided]
    fn lines(self) -> impl Iterator<Item = Result<String>> where Self: Sized;
    #[provided]
    fn split(self, end: u8) -> impl Iterator<Item = Result<Vec<u8>>> where Self: Sized;
    #[provided] #[lisp = "io-skip-until"]
    fn skip_until(&mut self, end: u8) -> Result<usize>;
}
pub trait Write {
    #[lisp = "io-write"]
    fn write(&mut self, buf: &[u8]) -> Result<usize>;
    #[lisp = "io-flush"]
    fn flush(&mut self) -> Result<()>;
    #[provided] #[lisp = "io-write-all"]
    fn write_all(&mut self, buf: &[u8]) -> Result<()>;
    #[provided] #[lisp = "io-write-arguments"]
    fn write_fmt(&mut self, args: Arguments<'_>) -> Result<()>;
    #[provided] #[lisp = "io-write-vectored"]
    fn write_vectored(&mut self, rows: &[IoSlice<'_>]) -> Result<usize>;
    #[provided]
    fn by_ref(&mut self) -> &mut Self where Self: Sized;
}
pub trait Seek {
    #[lisp = "io-seek"]
    fn seek(&mut self, to: SeekFrom) -> Result<u64>;
    #[provided] #[lisp = "io-rewind"]
    fn rewind(&mut self) -> Result<()>;
    #[provided] #[lisp = "io-stream-position"]
    fn stream_position(&mut self) -> Result<u64>;
    #[provided] #[lisp = "io-seek-relative"]
    fn seek_relative(&mut self, by: i64) -> Result<()>;
}
// (the runtime has the three, and makes one itself: see rt-io.lisp)
#[records = "seek"]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SeekFrom {
    Start(u64),
    End(i64),
    Current(i64),
}

// A row of bytes, one of several that are written by one call, or read into.
// (It is that row, as a Pin is its pointer.)
#[lisp = "io-slice"]
pub struct IoSlice<'a>;
#[lisp = "io-slice-mut"]
pub struct IoSliceMut<'a>;

impl<'a> IoSlice<'a> {
    pub fn new(row: &'a [u8]) -> IoSlice<'a>;
    pub fn advance(&mut self, count: usize);
    pub fn advance_slices(rows: &mut &mut [IoSlice<'a>], count: usize) {
        let mut left = count;
        let done = rows.iter().take_while(|row| {
            let whole = row.len() <= left;
            if whole {
                left -= row.len();
            }
            whole
        });
        let done = done.count();
        *rows = &mut mem::take(rows)[done..];
        match rows.first_mut() {
            Some(first) => first.advance(left),
            None => assert!(left == 0, "advancing io slices beyond their length"),
        }
    }
}
impl<'a> IoSliceMut<'a> {
    pub fn new(row: &'a mut [u8]) -> IoSliceMut<'a>;
    pub fn advance(&mut self, count: usize);
    pub fn advance_slices(rows: &mut &mut [IoSliceMut<'a>], count: usize) {
        let mut left = count;
        let done = rows.iter().take_while(|row| {
            let whole = row.len() <= left;
            if whole {
                left -= row.len();
            }
            whole
        });
        let done = done.count();
        *rows = &mut mem::take(rows)[done..];
        match rows.first_mut() {
            Some(first) => first.advance(left),
            None => assert!(left == 0, "advancing io slices beyond their length"),
        }
    }
}
implement!(Debug for IoSlice<'_>, IoSliceMut<'_>);
implement!(Clone, Copy for IoSlice<'_>);
impl Deref for IoSlice<'_> { type Target = [u8]; }
impl Deref for IoSliceMut<'_> { type Target = [u8]; }
impl DerefMut for IoSliceMut<'_> {}

#[lisp = "buf-reader"]
pub struct BufReader<R: ?Sized>;
#[lisp = "buf-writer"]
pub struct BufWriter<W: ?Sized + Write>;
#[lisp = "cursor"]
pub struct Cursor<T>;
#[lisp = "take"]
pub struct Take<T>;
#[lisp = "stdin"]
pub struct Stdin;
#[lisp = "stdout"]
pub struct Stdout;
#[lisp = "stderr"]
pub struct Stderr;
#[lisp = "stdin-lock"]
pub struct StdinLock<'a>;
#[lisp = "stdout-lock"]
pub struct StdoutLock<'a>;
#[lisp = "stderr-lock"]
pub struct StderrLock<'a>;
// (what `lines`, `split` and `bytes` give: iterators, as every iterator is
// here)
#[lisp = "iter"]
pub struct Lines<B>;
#[lisp = "iter"]
pub struct Split<B>;
#[lisp = "iter"]
pub struct Bytes<R>;

#[lisp = "io-error"]
pub struct Error;
pub type Result<T> = result::Result<T, Error>;
// What kind of thing went wrong. (Some of these Rust keeps to itself: a
// program cannot name them, and is shown them.)
#[lisp = "error-kind"]
pub enum ErrorKind {
    NotFound,
    PermissionDenied,
    ConnectionRefused,
    ConnectionReset,
    HostUnreachable,
    NetworkUnreachable,
    ConnectionAborted,
    NotConnected,
    AddrInUse,
    AddrNotAvailable,
    NetworkDown,
    BrokenPipe,
    AlreadyExists,
    WouldBlock,
    NotADirectory,
    IsADirectory,
    DirectoryNotEmpty,
    ReadOnlyFilesystem,
    FilesystemLoop,
    StaleNetworkFileHandle,
    InvalidInput,
    InvalidData,
    TimedOut,
    WriteZero,
    StorageFull,
    NotSeekable,
    QuotaExceeded,
    FileTooLarge,
    ResourceBusy,
    ExecutableFileBusy,
    Deadlock,
    CrossesDevices,
    TooManyLinks,
    InvalidFilename,
    ArgumentListTooLong,
    Interrupted,
    Unsupported,
    UnexpectedEof,
    OutOfMemory,
    InProgress,
    TooManyOpenFiles,
    InputOutputError,
    Other,
    Uncategorized,
}

impl Error {
    #[lisp = "io-error-custom"]
    pub fn new(
        kind: ErrorKind,
        cause: impl Into<Box<dyn error::Error + Send + Sync>>,
    ) -> Error;
    pub fn other(cause: impl Into<Box<dyn error::Error + Send + Sync>>) -> Error;
    #[lisp = "os-error"]
    pub fn from_raw_os_error(code: i32) -> Error;
    pub fn last_os_error() -> Error;
    #[lisp = "io-error-kind"]
    pub fn kind(&self) -> ErrorKind;
    #[lisp = "io-error-raw-os-error"]
    pub fn raw_os_error(&self) -> Option<i32>;
    // (what `new` was given: nothing of an error that the system made)
    #[lisp = "io-error-inner"]
    pub fn get_ref(&self) -> Option<&(dyn error::Error + Send + Sync + 'static)>;
    #[lisp = "io-error-inner"]
    pub fn get_mut(&mut self) -> Option<&mut (dyn error::Error + Send + Sync + 'static)>;
    #[lisp = "io-error-inner"]
    pub fn into_inner(self) -> Option<Box<dyn error::Error + Send + Sync>>;
    pub fn downcast<E: error::Error + Send + Sync + 'static>(self) -> result::Result<E, Error>;
}

impl Stdin {
    // (it locks itself for these, so `&self` will do)
    #[lisp = "io-read-line"]
    pub fn read_line(&self, line: &mut String) -> Result<usize>;
    #[lisp = "io-lines"]
    pub fn lines(self) -> Lines<StdinLock<'static>>;
    #[lisp = "standard-stream-lock"]
    pub fn lock(&self) -> StdinLock<'static>;
}
impl Stdout {
    #[lisp = "standard-stream-lock"]
    pub fn lock(&self) -> StdoutLock<'static>;
}
impl Stderr {
    #[lisp = "standard-stream-lock"]
    pub fn lock(&self) -> StderrLock<'static>;
}

impl<R: Read> BufReader<R> {
    pub fn new(inner: R) -> BufReader<R>;
    pub fn with_capacity(capacity: usize, inner: R) -> BufReader<R>;
}
impl<R: ?Sized> BufReader<R> {
    pub fn get_ref(&self) -> &R;
    pub fn get_mut(&mut self) -> &mut R;
}
impl<R> BufReader<R> {
    pub fn into_inner(self) -> R;
}
impl<W: Write> BufWriter<W> {
    pub fn new(inner: W) -> BufWriter<W>;
    pub fn with_capacity(capacity: usize, inner: W) -> BufWriter<W>;
    // (in Rust the error is an IntoInnerError, which has the writer in it)
    pub fn into_inner(self) -> Result<W>;
}
impl<W: ?Sized + Write> BufWriter<W> {
    pub fn get_ref(&self) -> &W;
    pub fn get_mut(&mut self) -> &mut W;
}
impl<T> Cursor<T> {
    pub fn new(inner: T) -> Cursor<T>;
    #[lisp = "cursor-inner"]
    pub fn into_inner(self) -> T;
    #[lisp = "cursor-inner"]
    pub fn get_ref(&self) -> &T;
    pub fn get_mut(&mut self) -> &mut T;
    #[lisp = "byte-reader-pos"]
    pub fn position(&self) -> u64;
    pub fn set_position(&mut self, to: u64);
}
impl<T> Take<T> {
    #[lisp = "limited-limit"]
    pub fn limit(&self) -> u64;
    #[lisp = "limited-set-limit"]
    pub fn set_limit(&mut self, limit: u64);
    pub fn into_inner(self) -> T;
    pub fn get_ref(&self) -> &T;
    pub fn get_mut(&mut self) -> &mut T;
}

implement!(Display, Debug for Error);
impl error::Error for Error {}
impl From<ErrorKind> for Error {}
#[lisp = "io-error-of-reserve"] impl From<TryReserveError> for Error {}
implement!(Display, Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash for ErrorKind);

implement!(Debug for Stdin, Stdout, Stderr, StdinLock, StdoutLock, StderrLock);
lifted!(Debug of BufReader);
lifted!(Debug of BufWriter);
lifted!(Debug, Clone, Default, PartialEq, Eq of Cursor);
lifted!(Debug of Take);

// ---- what is read from, and what is written to

// (nothing to read, and nowhere to write)
#[lisp = "empty"]
pub struct Empty;
#[lisp = "sink"]
pub struct Sink;
implement!(Debug, Clone, Copy, Default for Empty, Sink);
implement!(Read, BufRead for Empty);
implement!(Write for Sink, &Sink, Empty, &Empty);
pub fn empty() -> Empty;
pub fn sink() -> Sink;

// (one byte, again and again)
#[lisp = "repeat"]
pub struct Repeat;
#[lisp = "make-repeating"]
pub fn repeat(byte: u8) -> Repeat;
implement!(Debug, Read for Repeat);

// One reader after another, which is read from once the first is at its end.
#[derive(Debug)]
pub struct Chain<T, U> {
    first: T,
    second: U,
    done_first: bool,
}
impl<T, U> Chain<T, U> {
    pub fn into_inner(self) -> (T, U) { (self.first, self.second) }
    pub fn get_ref(&self) -> (&T, &U) { (&self.first, &self.second) }
    pub fn get_mut(&mut self) -> (&mut T, &mut U) { (&mut self.first, &mut self.second) }
}
impl<T: Read, U: Read> Read for Chain<T, U> {
    fn read(&mut self, buf: &mut [u8]) -> Result<usize> {
        if !self.done_first {
            let count = self.first.read(buf)?;
            if count > 0 || buf.is_empty() {
                return Ok(count);
            }
            self.done_first = true;
        }
        self.second.read(buf)
    }
}
impl<T: BufRead, U: BufRead> BufRead for Chain<T, U> {
    fn fill_buf(&mut self) -> Result<&[u8]> {
        if !self.done_first {
            self.done_first = self.first.fill_buf()?.is_empty();
        }
        if self.done_first { self.second.fill_buf() } else { self.first.fill_buf() }
    }
    fn consume(&mut self, amount: usize) {
        if self.done_first { self.second.consume(amount) } else { self.first.consume(amount) }
    }
}

implement!(Read for Stdin, StdinLock, &Stdin, &[u8]);
impl<R: Read> Read for BufReader<R> {}
impl<T: AsRef<[u8]>> Read for Cursor<T> {}
impl<T: Read> Read for Take<T> {}
impl<R: ?Sized + Read> Read for &mut R {}

implement!(BufRead for StdinLock, &[u8]);
impl<R: Read> BufRead for BufReader<R> {}
impl<T: AsRef<[u8]>> BufRead for Cursor<T> {}
impl<T: BufRead> BufRead for Take<T> {}
impl<B: ?Sized + BufRead> BufRead for &mut B {}

implement!(Write for Stdout, Stderr, StdoutLock, StderrLock, &Stdout, &Stderr, &mut [u8]);
impl<W: Write> Write for BufWriter<W> {}
impl Write for Cursor<Vec<u8>> {}
impl Write for Cursor<&mut Vec<u8>> {}
impl Write for Cursor<&mut [u8]> {}
impl<W: ?Sized + Write> Write for &mut W {}

implement!(Seek for Empty, Arc<File>);
impl<R: ?Sized + Seek> Seek for BufReader<R> {}
impl<W: ?Sized + Write + Seek> Seek for BufWriter<W> {}
impl<T: AsRef<[u8]>> Seek for Cursor<T> {}
impl<T: Seek> Seek for Take<T> {}
impl<S: ?Sized + Seek> Seek for &mut S {}

pub fn stdin() -> Stdin;
pub fn stdout() -> Stdout;
pub fn stderr() -> Stderr;
pub fn copy<R: ?Sized + Read, W: ?Sized + Write>(reader: &mut R, writer: &mut W) -> Result<u64>;
pub fn read_to_string<R: Read>(reader: R) -> Result<String>;

// std::io::prelude: the traits of this module, for a `use` of them all.
pub mod prelude {
    pub use super::{BufRead, Read, Seek, Write};
}

// Whether what is read from, or written to, is someone at a terminal.
pub trait IsTerminal {
    #[lisp = "terminal-p"]
    fn is_terminal(&self) -> bool;
}
implement!(IsTerminal for File, Stdin, StdinLock<'_>, Stdout, StdoutLock<'_>, Stderr, StderrLock<'_>,
           BorrowedFd<'_>, OwnedFd);

// A pipe of the program's own: each of its ends is a File.
#[lisp = "pipe-reader"]
pub struct PipeReader;
#[lisp = "pipe-writer"]
pub struct PipeWriter;
#[lisp = "open-pipe"]
pub fn pipe() -> Result<(PipeReader, PipeWriter)>;
impl PipeReader {
    #[lisp = "fd-duplicate"]
    pub fn try_clone(&self) -> Result<PipeReader>;
}
impl PipeWriter {
    #[lisp = "fd-duplicate"]
    pub fn try_clone(&self) -> Result<PipeWriter>;
}
implement!(Debug for PipeReader, PipeWriter);
implement!(Read for PipeReader, &PipeReader);
implement!(Write for PipeWriter, &PipeWriter);

unsupported! { type IntoInnerError, LineWriter, WriterPanicked; }
