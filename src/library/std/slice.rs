// std::slice: what a row is indexed by. (What a row itself has is with each
// trait.)

use crate::borrow::Borrow;
use crate::cmp::Ordering;
use crate::ops::{Range, RangeFrom, RangeFull, RangeInclusive, RangeTo, RangeToInclusive};

// What a row or text is indexed by, T being what is indexed: a `[u8]`, a
// `str`. Its Output is what indexing by it gives.
#[diagnostic::on_unimplemented(
    T = "str",
    Self = "{integer}",
    message = "the type `{T}` cannot be indexed by `{Self}`",
    label = "string indices are ranges of `usize`",
    note = "you can use `.chars().nth()` or `.bytes().nth()`"
)]
#[diagnostic::on_unimplemented(
    T = "str",
    message = "the type `{T}` cannot be indexed by `{Self}`",
    label = "string indices are ranges of `usize`"
)]
#[diagnostic::on_unimplemented(
    message = "the type `{T}` cannot be indexed by `{Self}`",
    label = "slice indices are of type `usize` or ranges of `usize`"
)]
pub trait SliceIndex<T: ?Sized> { type Output: ?Sized; }

// (what `iter` gives: an iterator, as every iterator is here, of references)
#[lisp = "iter"]
pub struct Iter<'a, T>;

macro_rules! parts {
    ($($range:ty),+) => {$(
        impl<T> SliceIndex<[T]> for $range { type Output = [T]; }
        impl SliceIndex<str> for $range { type Output = str; }
    )+};
}
impl<T> SliceIndex<[T]> for usize { type Output = T; }
parts!(Range<usize>, RangeInclusive<usize>, RangeFrom<usize>, RangeTo<usize>,
       RangeToInclusive<usize>, RangeFull);

unsupported! {
    type ArrayWindows, ChunkBy, ChunkByMut, Chunks, ChunksExact, ChunksExactMut, ChunksMut,
         EscapeAscii, GetDisjointMutError, IterMut, RChunks, RChunksExact, RChunksExactMut,
         RChunksMut, RSplit, RSplitMut, RSplitN, RSplitNMut, Split, SplitInclusive,
         SplitInclusiveMut, SplitMut, SplitN, SplitNMut, Windows;
    fn from_mut, from_raw_parts, from_raw_parts_mut, from_ref;
}

// What a row of rows, or of pieces of text, is put together into: one row or
// one text, with what is given in between, if anything is. (No program can
// name these two, which rustc keeps for nightly.)
trait Concat<Item: ?Sized> { type Output; }
trait Join<Between> { type Output; }

impl<S: Borrow<str>> Concat<str> for [S] { type Output = String; }
impl<T: Clone, V: Borrow<[T]>> Concat<T> for [V] { type Output = Vec<T>; }
impl<S: Borrow<str>> Join<&str> for [S] { type Output = String; }
impl<T: Clone, V: Borrow<[T]>> Join<&T> for [V] { type Output = Vec<T>; }
impl<T: Clone, V: Borrow<[T]>> Join<&[T]> for [V] { type Output = Vec<T>; }

impl<T> [T] {
    pub fn len(&self) -> usize;
    pub fn is_empty(&self) -> bool;

    // one of its elements, or all but that. (`get` takes a range as well in
    // Rust, and gives the part of the slice that it says.)
    #[lisp = "vec-first"]
    pub fn first(&self) -> Option<&T>;
    pub fn first_mut(&mut self) -> Option<&mut T>;
    #[lisp = "vec-last"]
    pub fn last(&self) -> Option<&T>;
    pub fn last_mut(&mut self) -> Option<&mut T>;
    #[lisp = "vec-get"]
    pub fn get(&self, at: usize) -> Option<&T>;
    pub fn get_mut(&mut self, at: usize) -> Option<&mut T>;
    #[lisp = "vec-split-first"]
    pub fn split_first(&self) -> Option<(&T, &[T])>;
    #[lisp = "vec-split-last"]
    pub fn split_last(&self) -> Option<(&T, &[T])>;

    // its elements or parts of it, one after the other
    #[lisp = "vec-iter"]
    pub fn iter(&self) -> impl Iterator<Item = &T>;
    pub fn iter_mut(&mut self) -> impl Iterator<Item = &mut T>;
    #[lisp = "vec-windows"]
    pub fn windows(&self, size: usize) -> impl Iterator<Item = &[T]>;
    #[lisp = "vec-chunks"]
    pub fn chunks(&self, size: usize) -> impl Iterator<Item = &[T]>;
    #[lisp = "vec-chunks"]
    pub fn chunks_mut(&mut self, size: usize) -> impl Iterator<Item = &mut [T]>;
    pub fn chunks_exact(&self, size: usize) -> impl Iterator<Item = &[T]>;
    pub fn chunks_exact_mut(&mut self, size: usize) -> impl Iterator<Item = &mut [T]>;
    pub fn rchunks(&self, size: usize) -> impl Iterator<Item = &[T]>;
    #[lisp = "slice-split-at"]
    pub fn split_at(&self, at: usize) -> (&[T], &[T]);
    #[lisp = "slice-split-at"]
    pub fn split_at_mut(&mut self, at: usize) -> (&mut [T], &mut [T]);

    // what is in it, and where
    pub fn contains(&self, wanted: &T) -> bool
    where
        T: PartialEq;
    pub fn binary_search(&self, wanted: &T) -> Result<usize, usize>
    where
        T: Ord;

    // its elements in another order
    #[lisp = "vec-swap"]
    pub fn swap(&mut self, one: usize, other: usize);
    pub fn reverse(&mut self);
    #[lisp = "slice-rotate-left"]
    pub fn rotate_left(&mut self, by: usize);
    #[lisp = "slice-rotate-right"]
    pub fn rotate_right(&mut self, by: usize);
    pub fn sort(&mut self)
    where
        T: Ord;
    pub fn sort_unstable(&mut self)
    where
        T: Ord;
    #[lisp = "vec-sort-by"]
    pub fn sort_by<F: FnMut(&T, &T) -> Ordering>(&mut self, order: F);
    #[lisp = "vec-sort-by"]
    pub fn sort_unstable_by<F: FnMut(&T, &T) -> Ordering>(&mut self, order: F);
    pub fn sort_by_key<K: Ord, F: FnMut(&T) -> K>(&mut self, key: F);
    pub fn sort_unstable_by_key<K: Ord, F: FnMut(&T) -> K>(&mut self, key: F);
    pub fn sort_by_cached_key<K: Ord, F: FnMut(&T) -> K>(&mut self, key: F);

    // other elements in it
    pub fn fill(&mut self, with: T)
    where
        T: Clone;
    #[lisp = "slice-copy-from"]
    pub fn copy_from_slice(&mut self, from: &[T])
    where
        T: Copy;
    pub fn clone_from_slice(&mut self, from: &[T])
    where
        T: Clone;

    // something new that is made of it
    pub fn to_vec(&self) -> Vec<T>
    where
        T: Clone;
    #[lisp = "slice-repeat"]
    pub fn repeat(&self, times: usize) -> Vec<T>
    where
        T: Copy;
    pub fn concat<Item: ?Sized>(&self) -> <[T] as Concat<Item>>::Output
    where
        [T]: Concat<Item>;
    pub fn join<Between>(&self, between: Between) -> <[T] as Join<Between>>::Output
    where
        [T]: Join<Between>;
}

// What the library says of a slice in Rust (docs/adr/0026). A Vec and an
// array find it here, as they find all that a slice has.
impl<T> [T] {
    // How many elements pass, in a slice where those that pass come first:
    // found by halving what is left to look at.
    pub fn partition_point<P: FnMut(&T) -> bool>(&self, mut passes: P) -> usize {
        let mut low = 0;
        let mut high = self.len();
        while low < high {
            let middle = low + (high - low) / 2;
            if passes(&self[middle]) {
                low = middle + 1;
            } else {
                high = middle;
            }
        }
        low
    }

    // Is each element no greater than the next? Two that cannot be compared
    // are not in order.
    pub fn is_sorted(&self) -> bool
    where
        T: PartialOrd,
    {
        let mut at = 1;
        while at < self.len() {
            if !(self[at - 1] <= self[at]) {
                return false;
            }
            at += 1;
        }
        true
    }

    // Are its first elements those of `start`?
    pub fn starts_with(&self, start: &[T]) -> bool
    where
        T: PartialEq,
    {
        start.len() <= self.len() && self[..start.len()] == *start
    }

    // Are its last elements those of `end`?
    pub fn ends_with(&self, end: &[T]) -> bool
    where
        T: PartialEq,
    {
        end.len() <= self.len() && self[self.len() - end.len()..] == *end
    }
}
