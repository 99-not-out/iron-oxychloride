// std::io: reading and writing.

use crate::error;
use crate::fmt::{Debug, Display};
use crate::hash::Hash;
use crate::result;

pub trait Read {
    #[lisp = "io-read"]
    fn read(&mut self, buf: &mut [u8]) -> Result<usize>;
    #[provided] #[lisp = "io-read-exact"]
    fn read_exact(&mut self, buf: &mut [u8]) -> Result<()>;
    #[provided] #[lisp = "io-read-to-end"]
    fn read_to_end(&mut self, buf: &mut Vec<u8>) -> Result<usize>;
    #[provided] #[lisp = "io-read-to-string"]
    fn read_to_string(&mut self, buf: &mut String) -> Result<usize>;
    #[provided]
    fn bytes(self) -> impl Iterator<Item = Result<u8>> where Self: Sized;
    #[provided]
    fn by_ref(&mut self) -> &mut Self where Self: Sized;
    #[provided]
    fn take(self, limit: u64) -> Take<Self> where Self: Sized;
    // (known by its name)
    #[provided] #[unsupported]
    fn chain<R: Read>(self, next: R) where Self: Sized;
}
pub trait BufRead: Read {
    #[provided] #[lisp = "io-read-line"]
    fn read_line(&mut self, buf: &mut String) -> Result<usize>;
    #[provided] #[lisp = "io-read-until"]
    fn read_until(&mut self, end: u8, buf: &mut Vec<u8>) -> Result<usize>;
    #[provided]
    fn lines(self) -> impl Iterator<Item = Result<String>> where Self: Sized;
    #[provided]
    fn split(self, end: u8) -> impl Iterator<Item = Result<Vec<u8>>> where Self: Sized;
    // (known by their names)
    #[provided] #[unsupported]
    fn fill_buf(&mut self) -> Result<&[u8]>;
    #[provided] #[unsupported]
    fn consume(&mut self, amount: usize);
    #[provided] #[unsupported]
    fn skip_until(&mut self, end: u8) -> Result<usize>;
}
pub trait Write {
    #[lisp = "io-write"]
    fn write(&mut self, buf: &[u8]) -> Result<usize>;
    #[lisp = "io-flush"]
    fn flush(&mut self) -> Result<()>;
    #[provided] #[lisp = "io-write-all"]
    fn write_all(&mut self, buf: &[u8]) -> Result<()>;
    #[provided]
    fn by_ref(&mut self) -> &mut Self where Self: Sized;
}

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
}

impl Stdin {
    // (it locks itself for these, so `&self` will do)
    #[lisp = "io-read-line"]
    pub fn read_line(&self, line: &mut String) -> Result<usize>;
    #[lisp = "io-lines"]
    pub fn lines(self) -> Lines<StdinLock<'static>>;
    pub fn lock(&self) -> StdinLock<'static>;
}
impl Stdout {
    pub fn lock(&self) -> StdoutLock<'static>;
}
impl Stderr {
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

pub fn stdin() -> Stdin;
pub fn stdout() -> Stdout;
pub fn stderr() -> Stderr;
pub fn copy<R: ?Sized + Read, W: ?Sized + Write>(reader: &mut R, writer: &mut W) -> Result<u64>;
pub fn read_to_string<R: Read>(reader: R) -> Result<String>;

// std::io::prelude: the traits of this module, for a `use` of them all.
pub mod prelude {
    pub use super::{BufRead, Read, Seek, Write};
}

unsupported! {
    trait IsTerminal, Seek;
    type Chain, IntoInnerError, IoSlice, IoSliceMut, LineWriter, PipeReader, PipeWriter,
         Repeat, SeekFrom, WriterPanicked;
    fn pipe, repeat;
}
