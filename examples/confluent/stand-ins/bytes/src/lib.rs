//! A stand-in for the crate `bytes`, in safe Rust: a row of bytes whose parts
//! are shared (`Bytes`), one that is being written (`BytesMut`), and reading
//! from and writing to either (`Buf`, `BufMut`).

use std::borrow::Borrow;
use std::cmp::Ordering;
use std::fmt;
use std::hash::{Hash, Hasher};
use std::ops::{Bound, Deref, DerefMut, RangeBounds};
use std::sync::Arc;

#[derive(Clone)]
pub struct Bytes {
    row: Arc<Vec<u8>>,
    from: usize,
    to: usize,
}

impl Bytes {
    pub fn new() -> Bytes {
        Bytes::from(Vec::new())
    }
    pub fn from_static(row: &'static [u8]) -> Bytes {
        Bytes::copy_from_slice(row)
    }
    pub fn copy_from_slice(row: &[u8]) -> Bytes {
        Bytes::from(row.to_vec())
    }
    pub fn len(&self) -> usize {
        self.to - self.from
    }
    pub fn is_empty(&self) -> bool {
        self.from == self.to
    }
    pub fn is_unique(&self) -> bool {
        Arc::strong_count(&self.row) == 1
    }
    pub fn slice(&self, range: impl RangeBounds<usize>) -> Bytes {
        let start = match range.start_bound() {
            Bound::Included(n) => *n,
            Bound::Excluded(n) => *n + 1,
            Bound::Unbounded => 0,
        };
        let end = match range.end_bound() {
            Bound::Included(n) => *n + 1,
            Bound::Excluded(n) => *n,
            Bound::Unbounded => self.len(),
        };
        assert!(start <= end, "range start must not be greater than end: {start:?} <= {end:?}");
        assert!(end <= self.len(), "range end out of bounds: {end:?} <= {:?}", self.len());
        Bytes { row: Arc::clone(&self.row), from: self.from + start, to: self.from + end }
    }
    pub fn slice_ref(&self, part: &[u8]) -> Bytes {
        if part.is_empty() {
            return Bytes::new();
        }
        let (own, its) = (self.as_ptr() as usize, part.as_ptr() as usize);
        assert!(own <= its && its + part.len() <= own + self.len(), "the part is not of these bytes");
        self.slice(its - own..its - own + part.len())
    }
    pub fn split_to(&mut self, at: usize) -> Bytes {
        let front = self.slice(..at);
        self.from += at;
        front
    }
    pub fn split_off(&mut self, at: usize) -> Bytes {
        let back = self.slice(at..);
        self.to = self.from + at;
        back
    }
    pub fn truncate(&mut self, len: usize) {
        if len < self.len() {
            self.to = self.from + len;
        }
    }
    pub fn clear(&mut self) {
        self.truncate(0);
    }
    pub fn try_into_mut(self) -> Result<BytesMut, Bytes> {
        let (from, to) = (self.from, self.to);
        match Arc::try_unwrap(self.row) {
            Ok(mut row) => {
                row.truncate(to);
                row.drain(..from);
                Ok(BytesMut { row })
            }
            Err(row) => Err(Bytes { row, from, to }),
        }
    }
}

impl Default for Bytes {
    fn default() -> Bytes {
        Bytes::new()
    }
}

#[derive(Clone, Default)]
pub struct BytesMut {
    row: Vec<u8>,
}

impl BytesMut {
    pub fn new() -> BytesMut {
        BytesMut { row: Vec::new() }
    }
    pub fn with_capacity(room: usize) -> BytesMut {
        BytesMut { row: Vec::with_capacity(room) }
    }
    pub fn zeroed(len: usize) -> BytesMut {
        BytesMut { row: vec![0; len] }
    }
    pub fn len(&self) -> usize {
        self.row.len()
    }
    pub fn is_empty(&self) -> bool {
        self.row.is_empty()
    }
    pub fn capacity(&self) -> usize {
        self.row.capacity()
    }
    pub fn reserve(&mut self, more: usize) {
        self.row.reserve(more);
    }
    pub fn resize(&mut self, len: usize, with: u8) {
        self.row.resize(len, with);
    }
    pub fn truncate(&mut self, len: usize) {
        self.row.truncate(len);
    }
    pub fn clear(&mut self) {
        self.row.clear();
    }
    pub fn extend_from_slice(&mut self, more: &[u8]) {
        self.row.extend_from_slice(more);
    }
    pub fn freeze(self) -> Bytes {
        Bytes::from(self.row)
    }
    pub fn split(&mut self) -> BytesMut {
        BytesMut { row: std::mem::take(&mut self.row) }
    }
    pub fn split_to(&mut self, at: usize) -> BytesMut {
        let back = self.row.split_off(at);
        BytesMut { row: std::mem::replace(&mut self.row, back) }
    }
    pub fn split_off(&mut self, at: usize) -> BytesMut {
        BytesMut { row: self.row.split_off(at) }
    }
}

impl Deref for Bytes {
    type Target = [u8];
    fn deref(&self) -> &[u8] {
        &self.row[self.from..self.to]
    }
}
impl Deref for BytesMut {
    type Target = [u8];
    fn deref(&self) -> &[u8] {
        &self.row
    }
}
impl DerefMut for BytesMut {
    fn deref_mut(&mut self) -> &mut [u8] {
        &mut self.row
    }
}

impl From<Vec<u8>> for Bytes {
    fn from(row: Vec<u8>) -> Bytes {
        let to = row.len();
        Bytes { row: Arc::new(row), from: 0, to }
    }
}
impl From<String> for Bytes {
    fn from(text: String) -> Bytes {
        Bytes::from(text.into_bytes())
    }
}
impl From<&'static [u8]> for Bytes {
    fn from(row: &'static [u8]) -> Bytes {
        Bytes::from_static(row)
    }
}
impl From<&'static str> for Bytes {
    fn from(text: &'static str) -> Bytes {
        Bytes::from_static(text.as_bytes())
    }
}
impl From<BytesMut> for Bytes {
    fn from(bytes: BytesMut) -> Bytes {
        bytes.freeze()
    }
}
impl From<Bytes> for Vec<u8> {
    fn from(bytes: Bytes) -> Vec<u8> {
        bytes.to_vec()
    }
}
impl From<BytesMut> for Vec<u8> {
    fn from(bytes: BytesMut) -> Vec<u8> {
        bytes.row
    }
}
impl From<&[u8]> for BytesMut {
    fn from(row: &[u8]) -> BytesMut {
        BytesMut { row: row.to_vec() }
    }
}
impl From<Bytes> for BytesMut {
    fn from(bytes: Bytes) -> BytesMut {
        BytesMut { row: bytes.to_vec() }
    }
}

// What both have: they are their bytes, for whoever compares or shows them.
macro_rules! as_bytes {
    ($($name:ident),+) => { $(
        impl AsRef<[u8]> for $name {
            fn as_ref(&self) -> &[u8] {
                self
            }
        }
        impl Borrow<[u8]> for $name {
            fn borrow(&self) -> &[u8] {
                self
            }
        }
        impl PartialEq for $name {
            fn eq(&self, other: &$name) -> bool {
                **self == **other
            }
        }
        impl Eq for $name {}
        impl PartialOrd for $name {
            fn partial_cmp(&self, other: &$name) -> Option<Ordering> {
                Some(self.cmp(other))
            }
        }
        impl Ord for $name {
            fn cmp(&self, other: &$name) -> Ordering {
                (**self).cmp(&**other)
            }
        }
        impl Hash for $name {
            fn hash<H: Hasher>(&self, state: &mut H) {
                (**self).hash(state);
            }
        }
        impl PartialEq<[u8]> for $name {
            fn eq(&self, other: &[u8]) -> bool {
                **self == *other
            }
        }
        impl PartialEq<&[u8]> for $name {
            fn eq(&self, other: &&[u8]) -> bool {
                **self == **other
            }
        }
        impl PartialEq<Vec<u8>> for $name {
            fn eq(&self, other: &Vec<u8>) -> bool {
                **self == **other
            }
        }
        impl fmt::Debug for $name {
            fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
                f.write_str("b\"")?;
                for &byte in self.iter() {
                    match byte {
                        b'\n' => f.write_str("\\n")?,
                        b'\r' => f.write_str("\\r")?,
                        b'\t' => f.write_str("\\t")?,
                        b'\\' | b'"' => write!(f, "\\{}", byte as char)?,
                        0 => f.write_str("\\0")?,
                        0x20..=0x7e => write!(f, "{}", byte as char)?,
                        _ => write!(f, "\\x{byte:02x}")?,
                    }
                }
                f.write_str("\"")
            }
        }
    )+ };
}

as_bytes!(Bytes, BytesMut);

// Numbers, the most significant byte first.
macro_rules! gets {
    ($($name:ident $type:ty),+) => { $(
        fn $name(&mut self) -> $type {
            let mut row = [0; std::mem::size_of::<$type>()];
            self.copy_to_slice(&mut row);
            <$type>::from_be_bytes(row)
        }
    )+ };
}
macro_rules! puts {
    ($($name:ident $type:ty),+) => { $(
        fn $name(&mut self, n: $type) {
            self.put_slice(&n.to_be_bytes());
        }
    )+ };
}

pub trait Buf {
    fn remaining(&self) -> usize;
    fn chunk(&self) -> &[u8];
    fn advance(&mut self, count: usize);

    fn has_remaining(&self) -> bool {
        self.remaining() > 0
    }
    fn copy_to_slice(&mut self, to: &mut [u8]) {
        assert!(self.remaining() >= to.len(), "there are not that many bytes left");
        let mut done = 0;
        while done < to.len() {
            let chunk = self.chunk();
            let n = chunk.len().min(to.len() - done);
            to[done..done + n].copy_from_slice(&chunk[..n]);
            self.advance(n);
            done += n;
        }
    }
    fn copy_to_bytes(&mut self, len: usize) -> Bytes {
        let mut row = vec![0; len];
        self.copy_to_slice(&mut row);
        Bytes::from(row)
    }
    gets!(get_u8 u8, get_i8 i8, get_u16 u16, get_i16 i16, get_u32 u32, get_i32 i32, get_u64 u64, get_i64 i64, get_f64 f64);
}

impl Buf for Bytes {
    fn remaining(&self) -> usize {
        self.len()
    }
    fn chunk(&self) -> &[u8] {
        self
    }
    fn advance(&mut self, count: usize) {
        assert!(count <= self.len(), "cannot advance past `remaining`: {count:?} <= {:?}", self.len());
        self.from += count;
    }
}
impl Buf for BytesMut {
    fn remaining(&self) -> usize {
        self.len()
    }
    fn chunk(&self) -> &[u8] {
        self
    }
    fn advance(&mut self, count: usize) {
        self.row.drain(..count);
    }
}
impl Buf for &[u8] {
    fn remaining(&self) -> usize {
        self.len()
    }
    fn chunk(&self) -> &[u8] {
        self
    }
    fn advance(&mut self, count: usize) {
        *self = &self[count..];
    }
}

pub trait BufMut {
    fn put_slice(&mut self, row: &[u8]);

    fn put_bytes(&mut self, byte: u8, count: usize) {
        for _ in 0..count {
            self.put_slice(&[byte]);
        }
    }
    puts!(put_u8 u8, put_i8 i8, put_u16 u16, put_i16 i16, put_u32 u32, put_i32 i32, put_u64 u64, put_i64 i64, put_f64 f64);

    /// What is written to it goes at the end of this.
    fn writer(self) -> Writer<Self>
    where
        Self: Sized,
    {
        Writer { to: self }
    }
}

impl<B: BufMut + ?Sized> BufMut for &mut B {
    fn put_slice(&mut self, row: &[u8]) {
        (**self).put_slice(row);
    }
}

pub struct Writer<B> {
    to: B,
}

impl<B> Writer<B> {
    pub fn get_ref(&self) -> &B {
        &self.to
    }
    pub fn get_mut(&mut self) -> &mut B {
        &mut self.to
    }
    pub fn into_inner(self) -> B {
        self.to
    }
}

impl<B: BufMut> std::io::Write for Writer<B> {
    fn write(&mut self, row: &[u8]) -> std::io::Result<usize> {
        self.to.put_slice(row);
        Ok(row.len())
    }
    fn flush(&mut self) -> std::io::Result<()> {
        Ok(())
    }
}

impl BufMut for BytesMut {
    fn put_slice(&mut self, row: &[u8]) {
        self.row.extend_from_slice(row);
    }
}
impl BufMut for Vec<u8> {
    fn put_slice(&mut self, row: &[u8]) {
        self.extend_from_slice(row);
    }
}
