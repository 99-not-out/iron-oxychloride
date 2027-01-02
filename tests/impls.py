#!/usr/bin/env python3
"""Which of the library's types implement which of its traits: rustc's answers.

    python3 tests/impls.py          write tests/impls.expected again, from rustc

For every pair of a type and a bound below, rustc is asked whether the type
meets the bound, all in one program that it is given to check: each pair is a
line of its own, and the lines that rustc has an error for are the pairs that
do not hold. tests/impls.lisp asks the compiler the same of each pair, and
the two have to agree (docs/adr/0021).

The answers are kept in tests/impls.expected, which is never written by hand:

    use           the `use` lines that both are given
    types         every type that is asked about
    BOUND         and then for each bound, the types that meet it
    said          and what rustc says of a pair that does not hold: the bound,
                  the type, the number of the error and its first line

What rustc says is kept for three kinds of pair. `Never`, a trait that
nothing implements, is asked of every type: the line shows how rustc writes
the type. Every bound is asked of `Flint`, a struct that implements nothing:
the line shows the words of the bound's trait (but for `Any`, which every
type implements). And the pairs of SAID are
there for the type that rustc gives as the reason, which is not always the
one that was asked about.

Left out, with the reason: `Iterator` and `IntoIterator`, the `Fn` traits,
and the types `dyn Fn(..)` and the library's iterators. A parameter that is
bounded by one of those traits is no type parameter here: it stands for the
iterator or the closure (docs/reference/generics.md). So there is one type
for whatever is called, a `fn`, a closure or a `dyn Fn`, and one for
whatever yields a u8: and rustc has many, which differ in what they
implement.
"""

import json
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
EXPECTED = os.path.join(HERE, "impls.expected")

USES = """
use std::any::{Any, TypeId};
use std::array::TryFromSliceError;
use std::borrow::{Borrow, BorrowMut, Cow};
use std::cell::{BorrowError, BorrowMutError, Cell, LazyCell, OnceCell, Ref, RefCell, RefMut};
use std::cell::UnsafeCell;
use std::cmp::{Ordering, Reverse};
use std::collections::hash_map::{Entry, OccupiedEntry, VacantEntry};
use std::collections::{BTreeMap, BTreeSet, BinaryHeap, HashMap, HashSet, LinkedList};
use std::collections::{TryReserveError, VecDeque};
use std::char::{CharTryFromError, DecodeUtf16Error, ParseCharError, TryFromCharError};
use std::convert::{TryFrom, TryInto};
use std::env::{JoinPathsError, VarError};
use std::error::Error;
use std::ffi::{CStr, CString, FromBytesUntilNulError, FromBytesWithNulError, IntoStringError, NulError, OsStr, OsString};
use std::fmt::{self, Binary, Debug, Display, LowerExp, LowerHex, Octal, UpperExp, UpperHex};
use std::fs::{DirEntry, File, FileType, Metadata, OpenOptions};
use std::collections::hash_map::DefaultHasher;
use std::future::{Future, IntoFuture, Pending, Ready};
use std::hash::{BuildHasher, BuildHasherDefault, Hash, Hasher, RandomState};
use std::io::{self, BufRead, BufReader, BufWriter, Cursor, Read, Seek, Write};
use std::io::{IsTerminal, PipeReader, PipeWriter, Stderr, StderrLock, Stdin, StdinLock, Stdout, StdoutLock};
use std::os::fd::{AsFd, AsRawFd, BorrowedFd, FromRawFd, IntoRawFd, OwnedFd};
use std::os::unix::fs::{DirEntryExt, FileTypeExt, MetadataExt};
use std::path::{Component, PrefixComponent};
use std::iter::{Product, Sum};
use std::mem::{ManuallyDrop, MaybeUninit};
use std::ptr::NonNull;
use std::marker::{PhantomData, PhantomPinned};
use std::net::{AddrParseError, IpAddr, Ipv4Addr, Ipv6Addr, Shutdown, SocketAddr, SocketAddrV4};
use std::net::{SocketAddrV6, TcpListener, TcpStream, ToSocketAddrs};
use std::num::{IntErrorKind, NonZero, ParseFloatError, ParseIntError, Saturating, TryFromIntError, Wrapping};
use std::ops::{Add, AddAssign, BitAnd, BitAndAssign, BitOr, BitOrAssign, BitXor, BitXorAssign};
use std::ops::{Deref, DerefMut};
use std::ops::{Div, DivAssign, Index, IndexMut, Mul, MulAssign, Neg, Not, Range, RangeInclusive};
use std::ops::{Bound, RangeBounds, RangeFrom, RangeFull, RangeTo, RangeToInclusive};
use std::ops::{Rem, RemAssign, Shl, ShlAssign, Shr, ShrAssign, Sub, SubAssign};
use std::panic::{AssertUnwindSafe, PanicHookInfo};
use std::pin::Pin;
use std::task::{Context, Poll, Waker};
use std::panic::Location;
use std::path::{Path, PathBuf, StripPrefixError};
use std::process::{Child, ChildStderr, ChildStdin, ChildStdout, Command, ExitCode, ExitStatus, Output, Stdio};
use std::rc::Rc;
use std::slice::SliceIndex;
use std::str::{FromStr, ParseBoolError, Utf8Error};
use std::string::{FromUtf16Error, FromUtf8Error};
use std::sync::atomic::{AtomicBool, AtomicI16, AtomicI32, AtomicI64, AtomicI8, AtomicIsize};
use std::sync::atomic::{AtomicPtr, AtomicU16, AtomicU32, AtomicU64, AtomicU8, AtomicUsize};
use std::sync::mpsc::{Receiver, RecvError, RecvTimeoutError, SendError, Sender, SyncSender};
use std::sync::mpsc::{TryRecvError, TrySendError};
use std::sync::{Arc, Barrier, BarrierWaitResult, Condvar, LazyLock, Mutex, MutexGuard, Once, OnceLock};
use std::sync::{PoisonError, RwLock, RwLockReadGuard, RwLockWriteGuard, TryLockError, WaitTimeoutResult};
use std::thread::{AccessError, JoinHandle, LocalKey, Scope, ScopedJoinHandle, Thread, ThreadId};
use std::collections::binary_heap::PeekMut;
use std::mem::Discriminant;
use std::time::{Duration, Instant, SystemTime, SystemTimeError, TryFromFloatSecsError};
""".strip().split("\n")

# Every type of the library that the compiler has, and each kind of type that
# is made of others in the shapes that an impl tells apart: of what is and
# what is not `Copy`, `Eq`, `Ord`, `Default`, sized.
TYPES = """
i8 i16 i32 i64 i128 isize u8 u16 u32 u64 u128 usize f32 f64 bool char ()
str
String
&str
&&str
&String
&i32
&mut i32
&f64
&mut Vec<u8>
*const i32
*mut String
*const [u8]
Box<*mut u8>
NonNull<i32>
Option<NonNull<String>>
ManuallyDrop<String>
ManuallyDrop<f64>
MaybeUninit<u8>
MaybeUninit<String>
UnsafeCell<i32>
UnsafeCell<String>
AtomicPtr<i32>
AtomicPtr<String>
Pin<Box<i32>>
Pin<Box<String>>
Pin<&mut String>
Pin<Box<dyn Future<Output = u8>>>
Poll<i32>
Poll<String>
Waker
Context<'_>
Ready<u8>
Pending<u8>
&mut Ready<u8>
Box<dyn Future<Output = u8> + Unpin>
[u8]
&[u8]
&mut [u8]
[u8; 4]
&[u8; 4]
[f64; 2]
[String; 2]
[[u8; 2]; 2]
[i32; 0]
[i32; 33]
(u8,)
(i32, String)
(f64, u8)
(u8, u8, u8)
(String, Vec<u8>)
(u8, u8, u8, u8, u8, u8, u8, u8, u8, u8, u8, u8)
(u8, u8, u8, u8, u8, u8, u8, u8, u8, u8, u8, u8, u8)
Vec<u8>
Vec<String>
Vec<f64>
Vec<Vec<i32>>
Vec<Option<f64>>
Vec<(String, f64)>
Vec<Rc<i32>>
&Vec<u8>
Option<i32>
Option<String>
Option<f64>
Option<&str>
Option<Box<i32>>
Option<Ordering>
Option<fn(i32) -> i32>
Option<Rc<RefCell<i32>>>
Result<i32, String>
Result<u8, ParseIntError>
Result<(), io::Error>
Box<i32>
Box<str>
Box<[u8]>
Box<f64>
Box<dyn Error>
Box<dyn Error + Send + Sync>
Box<dyn Display>
Box<dyn Any + Send>
dyn Any
&dyn Any
dyn Error
&dyn Error
dyn Display
Rc<i32>
Rc<str>
Rc<[u8]>
Rc<f64>
Rc<RefCell<i32>>
Rc<RefCell<Vec<String>>>
std::rc::Weak<i32>
Arc<i32>
Arc<str>
Arc<Mutex<i32>>
Arc<Mutex<HashMap<String, i32>>>
std::sync::Weak<i32>
Cell<i32>
Cell<String>
RefCell<i32>
Ref<'static, i32>
Ref<'static, [i32]>
Ref<'static, str>
RefMut<'static, i32>
RefMut<'static, [i32]>
OnceCell<i32>
LazyCell<i32>
Mutex<i32>
MutexGuard<'static, i32>
RwLock<i32>
RwLockReadGuard<'static, i32>
RwLockWriteGuard<'static, i32>
OnceLock<i32>
LazyLock<i32>
PoisonError<i32>
TryLockError<i32>
Condvar
WaitTimeoutResult
Barrier
BarrierWaitResult
Once
AtomicBool
AtomicI8
AtomicI16
AtomicI32
AtomicI64
AtomicIsize
AtomicU8
AtomicU16
AtomicU32
AtomicU64
AtomicUsize
std::sync::atomic::Ordering
Sender<i32>
SyncSender<i32>
Receiver<i32>
SendError<i32>
SendError<String>
TrySendError<i32>
RecvError
TryRecvError
RecvTimeoutError
HashMap<String, i32>
HashMap<u8, f64>
HashMap<String, Vec<f64>>
Entry<'static, String, i32>
OccupiedEntry<'static, String, i32>
VacantEntry<'static, String, i32>
std::collections::btree_map::Entry<'static, String, i32>
std::collections::btree_map::OccupiedEntry<'static, String, i32>
HashSet<i32>
&HashSet<i32>
&HashSet<f64>
BTreeMap<i32, String>
BTreeMap<i32, f64>
BTreeSet<i32>
&BTreeSet<i32>
VecDeque<i32>
VecDeque<u8>
LinkedList<i32>
BinaryHeap<i32>
Range<i32>
Range<f64>
RangeInclusive<i32>
Range<usize>
RangeInclusive<usize>
RangeFrom<usize>
RangeTo<usize>
RangeToInclusive<usize>
RangeFrom<u8>
RangeFull
NonZero<u8>
NonZero<i32>
&NonZero<i32>
Option<NonZero<u32>>
Reverse<i32>
Reverse<f64>
Wrapping<u8>
Wrapping<i32>
&Wrapping<u8>
Wrapping<f64>
Saturating<u8>
Saturating<i32>
&Saturating<i32>
IntErrorKind
AccessError
AssertUnwindSafe<i32>
AssertUnwindSafe<String>
&AssertUnwindSafe<i32>
AssertUnwindSafe<Ready<i32>>
PhantomData<i32>
PhantomPinned
PhantomData<File>
Ordering
DefaultHasher
RandomState
BuildHasherDefault<DefaultHasher>
HashMap<i32, i32, BuildHasherDefault<DefaultHasher>>
HashSet<i32, BuildHasherDefault<DefaultHasher>>
Duration
Instant
SystemTime
SystemTimeError
TryFromFloatSecsError
Ipv4Addr
Ipv6Addr
IpAddr
SocketAddrV4
SocketAddrV6
SocketAddr
AddrParseError
&'static SocketAddr
&'static [SocketAddr]
(IpAddr, u16)
(Ipv4Addr, u16)
(&'static str, u16)
(String, u16)
([u8; 4], u16)
([u16; 8], u16)
TcpStream
TcpListener
&'static TcpStream
Arc<TcpStream>
Shutdown
[u8; 16]
[u16; 8]
Discriminant<Option<f64>>
PeekMut<'static, i32>
Path
&Path
PathBuf
&PathBuf
std::path::Display<'static>
fmt::Arguments<'static>
fmt::Alignment
fmt::DebugStruct<'static, 'static>
fmt::DebugTuple<'static, 'static>
fmt::DebugList<'static, 'static>
fmt::DebugSet<'static, 'static>
fmt::DebugMap<'static, 'static>
&'static mut fmt::Formatter<'static>
&'static mut String
&'static mut i32
StripPrefixError
OsStr
&OsStr
OsString
CStr
&CStr
CString
Box<CStr>
Rc<CStr>
Arc<CStr>
Box<Path>
Box<OsStr>
Rc<Path>
Arc<OsStr>
NulError
FromBytesWithNulError
FromBytesUntilNulError
IntoStringError
JoinPathsError
Component<'static>
PrefixComponent<'static>
OwnedFd
PipeReader
PipeWriter
BorrowedFd<'static>
File
OpenOptions
Metadata
FileType
DirEntry
BufReader<File>
BufWriter<File>
Cursor<Vec<u8>>
io::Take<File>
io::Repeat
&'static io::Repeat
io::Chain<File, io::Empty>
io::Chain<io::Empty, BufReader<File>>
io::Chain<File, i32>
Stdin
Stdout
Stderr
StdinLock<'static>
StdoutLock<'static>
StderrLock<'static>
io::Error
io::ErrorKind
fmt::Error
ParseIntError
ParseFloatError
ParseBoolError
ParseCharError
DecodeUtf16Error
CharTryFromError
TryFromCharError
TryFromIntError
TryFromSliceError
Utf8Error
FromUtf8Error
BorrowError
BorrowMutError
VarError
Thread
ThreadId
Location<'static>
TryReserveError
FromUtf16Error
Bound<u8>
Bound<String>
(Bound<usize>, Bound<usize>)
(Bound<&str>, Bound<&str>)
RangeFrom<char>
RangeTo<String>
Range<&str>
PanicHookInfo<'static>
TypeId
Cow<'static, str>
Cow<'static, [u8]>
Cow<'static, [f64]>
Cow<'static, Path>
Cow<'static, OsStr>
Cow<'static, i32>
Cow<'static, String>
Vec<Cow<'static, str>>
std::thread::Builder
JoinHandle<i32>
ScopedJoinHandle<'static, i32>
Scope<'static, 'static>
LocalKey<i32>
Command
Stdio
ExitStatus
ExitCode
std::io::Empty
std::io::Sink
std::io::IoSlice<'static>
std::io::IoSliceMut<'static>
Child
ChildStdin
ChildStdout
ChildStderr
Output
fn() -> u8
fn(i32) -> i32
fn(i32, i32) -> bool
""".split("\n")
TYPES = [t for line in TYPES for t in (line.split() if line.startswith("i8 ") else [line]) if t]

BOUNDS = """
Display
LowerHex
UpperHex
Binary
Octal
LowerExp
UpperExp
fmt::Write
fmt::Pointer
Debug
Clone
Copy
Default
PartialEq
Eq
PartialOrd
Ord
Hash
Hasher
BuildHasher
Error
Read
BufRead
IsTerminal
AsFd
AsRawFd
FromRawFd
IntoRawFd
MetadataExt
FileTypeExt
DirEntryExt
Write
Seek
Add
Sub
Mul
Div
Rem
BitAnd
BitOr
BitXor
Shl
Shr
Neg
Not
AddAssign
SubAssign
MulAssign
DivAssign
RemAssign
BitAndAssign
BitOrAssign
BitXorAssign
ShlAssign
ShrAssign
Add<Output = i32>
Add<&'static str>
Add<&'static str, Output = String>
Add<f64>
Add<Duration>
Add<Duration, Output = Instant>
Sub<Instant>
Sub<Instant, Output = Duration>
Mul<u32>
Mul<f64>
Mul<u32, Output = Duration>
Div<u32>
Shl<u32>
Shl<usize>
Neg<Output = f64>
Not<Output = bool>
AddAssign<&'static str>
AddAssign<Duration>
Add<&'static i32>
Sub<Duration>
Mul<Duration>
BitAnd<bool>
Shl<&'static u8>
AddAssign<&'static i32>
ShlAssign<u8>
BitOr<&'static HashSet<i32>>
BitOr<&'static HashSet<i32>, Output = HashSet<i32>>
Sub<&'static BTreeSet<i32>>
Index<usize>
Index<usize, Output = u8>
Index<Range<usize>>
Index<&'static str>
Index<&'static i32>
Index<&'static String>
Index<RangeFull>
RangeBounds<usize>
RangeBounds<u8>
RangeBounds<str>
Index<RangeFrom<usize>>
Index<RangeFrom<usize>, Output = str>
Index<Range<usize>, Output = [u8]>
IndexMut<usize>
IndexMut<Range<usize>>
SliceIndex<[u8]>
SliceIndex<[u8], Output = [u8]>
SliceIndex<str>
PartialEq<str>
PartialEq<&'static str>
PartialEq<String>
PartialEq<i32>
PartialEq<f64>
PartialOrd<str>
PartialOrd<f64>
PartialEq<&'static i32>
PartialEq<&'static String>
PartialEq<[u8]>
PartialEq<&'static [u8]>
PartialEq<&'static mut [u8]>
PartialEq<Vec<u8>>
PartialEq<[u8; 4]>
PartialEq<&'static [u8; 4]>
PartialEq<VecDeque<u8>>
PartialEq<Path>
PartialEq<&'static Path>
PartialEq<PathBuf>
PartialEq<OsStr>
PartialEq<&'static OsStr>
PartialEq<OsString>
PartialOrd<i32>
PartialEq<Cow<'static, str>>
PartialEq<Cow<'static, [u8]>>
PartialEq<Cow<'static, Path>>
PartialOrd<Cow<'static, OsStr>>
Add<Cow<'static, str>>
AddAssign<Cow<'static, str>>
Add<&'static str, Output = Cow<'static, str>>
From<Cow<'static, str>>
From<Cow<'static, [u8]>>
From<Cow<'static, Path>>
FromIterator<Cow<'static, str>>
Extend<Cow<'static, OsStr>>
PartialOrd<&'static i32>
PartialOrd<String>
PartialOrd<&'static str>
PartialOrd<[u8]>
PartialOrd<Vec<u8>>
PartialOrd<Path>
PartialOrd<&'static Path>
PartialOrd<PathBuf>
PartialOrd<OsStr>
PartialOrd<OsString>
PartialOrd<&'static OsStr>
PartialEq<&'static mut [u8; 4]>
PartialEq<&'static PathBuf>
PartialEq<&'static OsString>
PartialOrd<&'static [u8]>
PartialOrd<&'static String>
Future
Future<Output = u8>
IntoFuture
IntoFuture<Output = u8>
From<u8>
From<i32>
From<u32>
From<i64>
From<f32>
From<bool>
From<char>
From<&'static str>
From<String>
From<Vec<u8>>
From<[u8; 4]>
From<io::Error>
From<ParseIntError>
Into<i64>
Into<u64>
Into<usize>
Into<f64>
Into<String>
Into<Vec<u8>>
Into<PathBuf>
Into<Box<dyn Error>>
Into<Option<i32>>
TryFrom<i64>
TryFrom<u8>
TryFrom<usize>
TryFrom<i64, Error = TryFromIntError>
TryFrom<u32>
TryFrom<char>
TryFrom<&'static [u8]>
TryFrom<Vec<u8>>
TryInto<u8>
TryInto<i64>
TryInto<u8, Error = TryFromIntError>
TryInto<[u8; 4]>
From<i8>
From<i16>
From<u16>
From<u64>
From<isize>
From<usize>
From<&'static String>
From<&'static mut str>
From<Box<str>>
From<&'static [u8]>
From<&'static mut [u8]>
From<&'static [u8; 4]>
From<Box<[u8]>>
From<VecDeque<u8>>
From<BinaryHeap<i32>>
From<BinaryHeap<u8>>
From<Vec<i32>>
From<[i32; 3]>
From<[(String, i32); 2]>
From<[(i32, String); 2]>
From<PathBuf>
From<OsString>
From<Box<Path>>
From<Box<OsStr>>
Add<Wrapping<u8>>
Add<&'static Wrapping<u8>>
Add<Saturating<i32>>
AddAssign<u8>
AddAssign<&'static u8>
AddAssign<Wrapping<u8>>
MulAssign<i32>
Sum<Wrapping<u8>>
Sum<&'static Wrapping<u8>>
Product<Saturating<i32>>
Shl<usize>
Shr<usize>
Shl<&'static usize>
ShlAssign<usize>
Shl<u8>
From<&'static Path>
From<&'static OsStr>
From<io::ErrorKind>
From<File>
From<Ipv4Addr>
From<Ipv6Addr>
From<SocketAddrV4>
From<[u8; 16]>
From<[u16; 8]>
From<(IpAddr, u16)>
From<([u8; 4], u16)>
From<ChildStdin>
From<ChildStdout>
From<ChildStderr>
ToSocketAddrs
PartialEq<IpAddr>
PartialEq<Ipv4Addr>
PartialOrd<IpAddr>
PartialOrd<Ipv6Addr>
Into<IpAddr>
Into<SocketAddr>
FromStr
FromStr<Err = AddrParseError>
FromStr<Err = ParseIntError>
FromStr<Err = ParseBoolError>
AsRef<str>
AsRef<[u8]>
AsRef<Path>
AsRef<OsStr>
AsRef<Vec<u8>>
AsRef<i32>
AsRef<[i32]>
AsMut<[u8]>
AsMut<str>
AsMut<i32>
AsMut<Vec<u8>>
ToOwned
ToOwned<Owned = String>
ToOwned<Owned = Vec<u8>>
ToString
Borrow<str>
Borrow<[u8]>
Borrow<i32>
Borrow<Path>
Borrow<String>
Borrow<OsStr>
BorrowMut<str>
BorrowMut<[u8]>
BorrowMut<i32>
BorrowMut<Vec<u8>>
BorrowMut<String>
Deref
Deref<Target = str>
Deref<Target = [u8]>
Deref<Target = i32>
Deref<Target = Vec<u8>>
Deref<Target = Path>
Deref<Target = OsStr>
DerefMut
Any
Sum
Sum<i32>
Sum<&'static i32>
Sum<u8>
Sum<f64>
Sum<&'static f64>
Sum<Duration>
Sum<&'static Duration>
Sum<Option<i32>>
Sum<Result<i32, String>>
Product
Product<i32>
Product<&'static i32>
Product<f64>
Product<Option<i32>>
Product<Result<i32, String>>
Extend<u8>
Extend<&'static u8>
Extend<i32>
Extend<&'static i32>
Extend<f64>
Extend<char>
Extend<&'static char>
Extend<&'static str>
Extend<String>
Extend<(String, i32)>
Extend<(i32, String)>
Extend<(&'static i32, &'static f64)>
Extend<PathBuf>
Extend<&'static Path>
Extend<OsString>
Extend<()>
Extend<(char, u8)>
FromIterator<u8>
FromIterator<&'static u8>
FromIterator<i32>
FromIterator<f64>
FromIterator<char>
FromIterator<&'static char>
FromIterator<&'static str>
FromIterator<String>
FromIterator<(String, i32)>
FromIterator<(i32, String)>
FromIterator<Option<i32>>
FromIterator<Result<i32, String>>
FromIterator<Result<u8, ParseIntError>>
FromIterator<Result<(), io::Error>>
FromIterator<()>
FromIterator<PathBuf>
FromIterator<&'static Path>
FromIterator<OsString>
FromIterator<(char, u8)>
""".strip().split("\n")


# asked of every type, and of which every bound is asked: see the top of the file
LOCAL = ["struct Flint;", "trait Never {}"]

# the bounds that even `Flint` meets, and that rustc has no words for
MET_BY_ALL = ["Any"]

# pairs that do not hold for a reason further in: a `&f64` is not Eq because an f64 is not
SAID = [
    ("Eq", "&f64"),
    ("Ord", "Option<f64>"),
    ("Hash", "Vec<f64>"),
    ("Hash", "Option<Rc<RefCell<i32>>>"),
    ("Debug", "Cell<String>"),
    ("Copy", "[String; 2]"),
    ("Clone", "Result<(), io::Error>"),
    ("Display", "Arc<Mutex<i32>>"),
    ("Default", "Box<dyn Display>"),
    ("PartialEq", "Arc<Mutex<i32>>"),
    ("PartialOrd", "Box<dyn Error>"),
    ("Ord", "(f64, u8)"),
    ("Eq", "HashMap<u8, f64>"),
    ("Hash", "BTreeMap<i32, f64>"),
]


def rustc_errors(source, numbered=False):
    """The lines of SOURCE that rustc has an error for, and what it said of each:
    with NUMBERED, the number of the error as well, as (number, words)."""
    with tempfile.TemporaryDirectory() as tmp:
        path = os.path.join(tmp, "impls.rs")
        with open(path, "w") as f:
            f.write(source)
        done = subprocess.run(
            ["rustc", "--edition", "2021", "--crate-type", "lib", "--emit", "metadata",
             "--error-format", "json", "-o", os.path.join(tmp, "impls.rmeta"), path],
            capture_output=True, text=True)
    errors = {}
    for line in done.stderr.splitlines():
        if not line.startswith("{"):
            continue
        said = json.loads(line)
        if said.get("level") != "error":
            continue
        at = [span["line_start"] for span in said.get("spans", []) if span.get("is_primary")]
        if at and numbered:
            errors.setdefault(at[0], ((said.get("code") or {}).get("code") or "E----",
                                      said.get("message")))
        elif at:
            errors.setdefault(at[0], said.get("message"))
        elif not said.get("message", "").startswith("aborting due to"):
            sys.exit("rustc has an error that is at no line: %s" % said.get("message"))
    if done.returncode != 0 and not errors:
        sys.exit("rustc failed and said nothing of a line:\n" + done.stderr[:2000])
    return errors


def needs(unsized_too):
    """A function for each bound, whose type parameter has to meet it. A trait
    that asks for `Self: Sized` cannot be asked of what has no size."""
    return ["fn need_%d<T: %s%s>() {}" % (b, "?Sized + " if b in unsized_too else "", bound)
            for b, bound in enumerate(BOUNDS)]


def ask_rustc():
    head = ["#![allow(warnings)]"] + USES
    # which bounds can be asked of a type without a size
    every = set(range(len(BOUNDS)))
    errors = rustc_errors("\n".join(head + needs(every)) + "\n")
    sized_only = {line - len(head) - 1 for line in errors}
    if not sized_only <= every:
        sys.exit("rustc has an error in what is not a bound: %s" % errors)
    lines = head + needs(every - sized_only)
    asked = {}
    for b, bound in enumerate(BOUNDS):
        for ty in TYPES:
            lines.append("fn pair_%d_%d() { need_%d::<%s>(); }" % (b, len(asked), b, ty))
            asked[len(lines)] = (bound, ty)
    errors = rustc_errors("\n".join(lines) + "\n")
    for line, message in errors.items():
        if line not in asked:
            sys.exit("rustc has an error that is about no pair: line %d: %s" % (line, message))
    return {asked[line] for line in errors}, what_rustc_says(head, every - sized_only)


def what_rustc_says(head, unsized_too):
    """(bound, type, number, words) for each pair whose words are kept."""
    for bound, ty in SAID:
        if bound not in BOUNDS or ty not in TYPES:
            sys.exit("SAID has a pair that is not of BOUNDS and TYPES: %s, %s" % (bound, ty))
    lines = head + LOCAL + needs(unsized_too) + ["fn never<T: Never + ?Sized>() {}"]
    asked = {}

    def ask(bound, ty, call):
        lines.append("fn said_%d() { %s::<%s>(); }" % (len(asked), call, ty))
        asked[len(lines)] = (bound, ty)

    for ty in TYPES:
        ask("Never", ty, "never")
    for b, bound in enumerate(BOUNDS):
        if bound not in MET_BY_ALL:
            ask(bound, "Flint", "need_%d" % b)
    for bound, ty in SAID:
        ask(bound, ty, "need_%d" % BOUNDS.index(bound))
    errors = rustc_errors("\n".join(lines) + "\n", numbered=True)
    said = []
    for line in sorted(asked):
        if line not in errors:
            sys.exit("rustc has no error for a pair whose words are wanted: %s of %s" % asked[line])
        said.append(asked[line] + errors[line])
    if set(errors) - set(asked):
        sys.exit("rustc has an error that is about no pair: %s" % errors)
    return said


def main():
    if sys.argv[1:]:
        sys.exit(__doc__)
    refused, said = ask_rustc()
    with open(EXPECTED, "w") as out:
        out.write("use\n")
        for line in USES:
            out.write("\t%s\n" % line)
        out.write("types\n")
        for ty in TYPES:
            out.write("\t%s\n" % ty)
        for bound in BOUNDS:
            out.write("%s\n" % bound)
            for ty in TYPES:
                if (bound, ty) not in refused:
                    out.write("\t%s\n" % ty)
        out.write("said\n")
        for entry in said:
            out.write("\t%s\n" % "\t".join(entry))
    pairs = len(BOUNDS) * len(TYPES)
    print("%d pairs of %d types and %d bounds: %d hold; what rustc says of %d that do not"
          % (pairs, len(TYPES), len(BOUNDS), pairs - len(refused), len(said)))


if __name__ == "__main__":
    main()
