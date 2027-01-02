// std::slice: what a row is indexed by. (What a row itself has is with each
// trait.)

use crate::borrow::Borrow;
use crate::cmp::Ordering;
use crate::ops::{Bound, Range, RangeBounds, RangeFrom, RangeFull, RangeInclusive, RangeTo};
use crate::ops::RangeToInclusive;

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

impl<'a, T> Iter<'a, T> {
    #[lisp = "iter-items-left"]
    pub fn as_slice(&self) -> &'a [T];
}

// What is taken a number at a time and no fewer, and what that leaves over.
// (An `RChunksExact` is the same here, an iterator of `&[T]`, and so has what
// this has.)
#[lisp = "iter"]
pub struct ChunksExact<'a, T>;
#[lisp = "iter"]
pub struct RChunksExact<'a, T>;
#[lisp = "iter"]
pub struct ChunksExactMut<'a, T>;
#[lisp = "iter"]
pub struct RChunksExactMut<'a, T>;

impl<'a, T> ChunksExact<'a, T> {
    #[lisp = "chunks-left-over"]
    pub fn remainder(&self) -> &'a [T];
}
impl<'a, T> ChunksExactMut<'a, T> {
    #[lisp = "chunks-left-over"]
    pub fn into_remainder(self) -> &'a mut [T];
}

macro_rules! parts {
    ($($range:ty),+) => {$(
        impl<T> SliceIndex<[T]> for $range { type Output = [T]; }
        impl SliceIndex<str> for $range { type Output = str; }
    )+};
}
impl<T> SliceIndex<[T]> for usize { type Output = T; }
parts!(Range<usize>, RangeInclusive<usize>, RangeFrom<usize>, RangeTo<usize>,
       RangeToInclusive<usize>, RangeFull, (Bound<usize>, Bound<usize>));

iterators! {
    EscapeAscii<'a> of u8;
    IterMut<'a, T> of &'a mut T;
    Windows<'a, T> of &'a [T];
    Chunks<'a, T> of &'a [T];
    RChunks<'a, T> of &'a [T];
    ChunksMut<'a, T> of &'a mut [T];
    RChunksMut<'a, T> of &'a mut [T];
    ChunkBy<'a, T, P> of &'a [T];
    Split<'a, T, P> of &'a [T];
    SplitInclusive<'a, T, P> of &'a [T];
    SplitN<'a, T, P> of &'a [T];
    RSplit<'a, T, P> of &'a [T];
    RSplitN<'a, T, P> of &'a [T];
    ChunkByMut<'a, T, P> of &'a mut [T];
    SplitMut<'a, T, P> of &'a mut [T];
    SplitInclusiveMut<'a, T, P> of &'a mut [T];
    SplitNMut<'a, T, P> of &'a mut [T];
    RSplitMut<'a, T, P> of &'a mut [T];
    RSplitNMut<'a, T, P> of &'a mut [T];
}
unsupported! {
    type ArrayWindows, GetDisjointMutError;
    fn from_mut;
}

pub unsafe fn from_raw_parts<'a, T>(start: *const T, len: usize) -> &'a [T];
pub unsafe fn from_raw_parts_mut<'a, T>(start: *mut T, len: usize) -> &'a mut [T];

// (a row that has the one value in it: nothing can change what a `&` is to)
pub fn from_ref<T>(value: &T) -> &[T];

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

    // one of its elements, or all but that; or, of a range, a part of it
    #[lisp = "vec-first"]
    pub fn first(&self) -> Option<&T>;
    pub fn first_mut(&mut self) -> Option<&mut T>;
    #[lisp = "vec-last"]
    pub fn last(&self) -> Option<&T>;
    pub fn last_mut(&mut self) -> Option<&mut T>;
    pub fn get<I: SliceIndex<[T]>>(&self, at: I) -> Option<&I::Output>;
    pub fn get_mut<I: SliceIndex<[T]>>(&mut self, at: I) -> Option<&mut I::Output>;
    // (checked all the same)
    pub unsafe fn get_unchecked<I: SliceIndex<[T]>>(&self, at: I) -> &I::Output;
    pub unsafe fn get_unchecked_mut<I: SliceIndex<[T]>>(&mut self, at: I) -> &mut I::Output;

    #[lisp = "row-start"]
    pub fn as_ptr(&self) -> *const T;
    #[lisp = "row-start"]
    pub fn as_mut_ptr(&mut self) -> *mut T;
    pub fn as_ptr_range(&self) -> Range<*const T> {
        let start = self.as_ptr();
        start..start.wrapping_add(self.len())
    }
    pub fn as_mut_ptr_range(&mut self) -> Range<*mut T> {
        let start = self.as_mut_ptr();
        start..start.wrapping_add(self.len())
    }
    #[lisp = "vec-split-first"]
    pub fn split_first(&self) -> Option<(&T, &[T])>;
    #[lisp = "vec-split-last"]
    pub fn split_last(&self) -> Option<(&T, &[T])>;
    pub fn split_first_mut(&mut self) -> Option<(&mut T, &mut [T])>;
    pub fn split_last_mut(&mut self) -> Option<(&mut T, &mut [T])>;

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
    pub fn rchunks_mut(&mut self, size: usize) -> impl Iterator<Item = &mut [T]>;
    pub fn rchunks_exact(&self, size: usize) -> impl Iterator<Item = &[T]>;
    pub fn rchunks_exact_mut(&mut self, size: usize) -> impl Iterator<Item = &mut [T]>;

    // the parts of it between the elements that pass
    pub fn split<F: FnMut(&T) -> bool>(&self, ends_here: F) -> Split<'_, T, F>;
    pub fn split_mut<F: FnMut(&T) -> bool>(&mut self, ends_here: F) -> SplitMut<'_, T, F>;
    pub fn split_inclusive<F: FnMut(&T) -> bool>(&self, ends_here: F) -> SplitInclusive<'_, T, F>;
    pub fn split_inclusive_mut<F: FnMut(&T) -> bool>(&mut self, ends_here: F) -> SplitInclusiveMut<'_, T, F>;
    pub fn rsplit<F: FnMut(&T) -> bool>(&self, ends_here: F) -> RSplit<'_, T, F>;
    pub fn rsplit_mut<F: FnMut(&T) -> bool>(&mut self, ends_here: F) -> RSplitMut<'_, T, F>;
    pub fn splitn<F: FnMut(&T) -> bool>(&self, most: usize, ends_here: F) -> SplitN<'_, T, F>;
    pub fn splitn_mut<F: FnMut(&T) -> bool>(&mut self, most: usize, ends_here: F) -> SplitNMut<'_, T, F>;
    pub fn rsplitn<F: FnMut(&T) -> bool>(&self, most: usize, ends_here: F) -> RSplitN<'_, T, F>;
    pub fn rsplitn_mut<F: FnMut(&T) -> bool>(&mut self, most: usize, ends_here: F) -> RSplitNMut<'_, T, F>;
    #[lisp = "slice-chunk-by"]
    pub fn chunk_by<F: FnMut(&T, &T) -> bool>(&self, together: F) -> ChunkBy<'_, T, F>;
    #[lisp = "slice-chunk-by"]
    pub fn chunk_by_mut<F: FnMut(&T, &T) -> bool>(&mut self, together: F) -> ChunkByMut<'_, T, F>;
    #[lisp = "slice-split-at"]
    pub fn split_at(&self, at: usize) -> (&[T], &[T]);
    #[lisp = "slice-split-at"]
    pub fn split_at_mut(&mut self, at: usize) -> (&mut [T], &mut [T]);

    // pieces of it whose length is part of their type. (Those of `as_chunks`
    // are in a row again, where each is a value: so they are copies, and there
    // is none to change it by.)
    pub fn as_array<const N: usize>(&self) -> Option<&[T; N]>;
    pub fn as_mut_array<const N: usize>(&mut self) -> Option<&mut [T; N]>;
    pub fn first_chunk<const N: usize>(&self) -> Option<&[T; N]>;
    pub fn first_chunk_mut<const N: usize>(&mut self) -> Option<&mut [T; N]>;
    pub fn last_chunk<const N: usize>(&self) -> Option<&[T; N]>;
    pub fn last_chunk_mut<const N: usize>(&mut self) -> Option<&mut [T; N]>;
    pub fn split_first_chunk<const N: usize>(&self) -> Option<(&[T; N], &[T])>;
    pub fn split_first_chunk_mut<const N: usize>(&mut self) -> Option<(&mut [T; N], &mut [T])>;
    pub fn split_last_chunk<const N: usize>(&self) -> Option<(&[T], &[T; N])>;
    pub fn split_last_chunk_mut<const N: usize>(&mut self) -> Option<(&mut [T], &mut [T; N])>;
    pub fn as_chunks<const N: usize>(&self) -> (&[[T; N]], &[T]);
    pub fn as_rchunks<const N: usize>(&self) -> (&[T], &[[T; N]]);
    pub fn array_windows<const N: usize>(&self) -> impl Iterator<Item = &[T; N]>;

    // what is in it, and where
    pub fn contains(&self, wanted: &T) -> bool
    where
        T: PartialEq;
    pub fn binary_search(&self, wanted: &T) -> Result<usize, usize>
    where
        T: Ord;
    #[lisp = "vec-binary-search-by"]
    pub fn binary_search_by<'a, F: FnMut(&'a T) -> Ordering>(&'a self, order: F) -> Result<usize, usize>;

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

    #[lisp = "slice-copy-within"]
    pub fn copy_within<R: RangeBounds<usize>>(&mut self, from: R, to: usize)
    where
        T: Copy;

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

    pub fn is_sorted_by<'a, F: FnMut(&'a T, &'a T) -> bool>(&'a self, mut in_order: F) -> bool {
        (1..self.len()).all(|at| in_order(&self[at - 1], &self[at]))
    }
    pub fn is_sorted_by_key<'a, F: FnMut(&'a T) -> K, K: PartialOrd>(&'a self, key: F) -> bool {
        self.iter().is_sorted_by_key(key)
    }
    pub fn binary_search_by_key<'a, B: Ord, F: FnMut(&'a T) -> B>(&'a self, wanted: &B, mut key: F) -> Result<usize, usize> {
        self.binary_search_by(|item| key(item).cmp(wanted))
    }

    pub fn split_at_checked(&self, at: usize) -> Option<(&[T], &[T])> {
        if at <= self.len() { Some(self.split_at(at)) } else { None }
    }
    pub fn split_at_mut_checked(&mut self, at: usize) -> Option<(&mut [T], &mut [T])> {
        if at <= self.len() { Some(self.split_at_mut(at)) } else { None }
    }
    // (what must not be is looked for all the same)
    pub unsafe fn split_at_unchecked(&self, at: usize) -> (&[T], &[T]) { self.split_at(at) }
    pub unsafe fn split_at_mut_unchecked(&mut self, at: usize) -> (&mut [T], &mut [T]) {
        self.split_at_mut(at)
    }

    pub fn fill_with<F: FnMut() -> T>(&mut self, mut make: F) {
        for at in 0..self.len() {
            self[at] = make();
        }
    }
    pub fn swap_with_slice(&mut self, other: &mut [T]) {
        assert!(self.len() == other.len(), "destination and source slices have different lengths");
        for at in 0..self.len() {
            crate::mem::swap(&mut self[at], &mut other[at]);
        }
    }

    // The element that would be at `at` if they were in order, those that are
    // no greater before it and those that are no less after. (Here they are all
    // put in order, which is more than is asked.)
    pub fn select_nth_unstable(&mut self, at: usize) -> (&mut [T], &mut T, &mut [T])
    where
        T: Ord,
    {
        self.select_nth_unstable_by(at, |a, b| a.cmp(b))
    }
    pub fn select_nth_unstable_by<F: FnMut(&T, &T) -> Ordering>(&mut self, at: usize, order: F) -> (&mut [T], &mut T, &mut [T]) {
        let len = self.len();
        assert!(at < len, "partition_at_index index {at} greater than length of slice {len}");
        self.sort_by(order);
        let (below, rest) = self.split_at_mut(at);
        let (chosen, above) = rest.split_first_mut().unwrap();
        (below, chosen, above)
    }
    pub fn select_nth_unstable_by_key<K: Ord, F: FnMut(&T) -> K>(&mut self, at: usize, mut key: F) -> (&mut [T], &mut T, &mut [T]) {
        self.select_nth_unstable_by(at, |a, b| key(a).cmp(&key(b)))
    }

    // The rest of it, where it starts, or ends, with the elements of `part`.
    pub fn strip_prefix<P: SlicePattern<T> + ?Sized>(&self, part: &P) -> Option<&[T]>
    where
        T: PartialEq;
    pub fn strip_suffix<P: SlicePattern<T> + ?Sized>(&self, part: &P) -> Option<&[T]>
    where
        T: PartialEq;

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

// What a slice can be asked to begin or end with. (Rust's own trait for it is
// not one that a program may name yet.)
trait SlicePattern<T> {}
impl<T> SlicePattern<T> for [T] {}
impl<T, const N: usize> SlicePattern<T> for [T; N] {}

impl<T, const N: usize> [[T; N]] {
    #[lisp = "rows-flattened"]
    pub fn as_flattened(&self) -> &[T];
}

// Bytes, taken as the text of ASCII that they may be.
impl [u8] {
    pub fn is_ascii(&self) -> bool { self.iter().all(|byte| byte.is_ascii()) }
    pub fn escape_ascii(&self) -> EscapeAscii<'_> {
        self.iter().flat_map(|byte| byte.escape_ascii()).collect::<Vec<u8>>().into_iter()
    }
    pub fn eq_ignore_ascii_case(&self, other: &[u8]) -> bool {
        self.len() == other.len() && self.iter().zip(other).all(|(a, b)| a.eq_ignore_ascii_case(b))
    }
    pub fn to_ascii_uppercase(&self) -> Vec<u8> { self.iter().map(|byte| byte.to_ascii_uppercase()).collect() }
    pub fn to_ascii_lowercase(&self) -> Vec<u8> { self.iter().map(|byte| byte.to_ascii_lowercase()).collect() }
    pub fn make_ascii_uppercase(&mut self) {
        for byte in self {
            *byte = byte.to_ascii_uppercase();
        }
    }
    pub fn make_ascii_lowercase(&mut self) {
        for byte in self {
            *byte = byte.to_ascii_lowercase();
        }
    }
    pub fn trim_ascii_start(&self) -> &[u8] {
        let blank = self.iter().take_while(|byte| byte.is_ascii_whitespace()).count();
        &self[blank..]
    }
    pub fn trim_ascii_end(&self) -> &[u8] {
        let blank = self.iter().rev().take_while(|byte| byte.is_ascii_whitespace()).count();
        &self[..self.len() - blank]
    }
    pub fn trim_ascii(&self) -> &[u8] { self.trim_ascii_start().trim_ascii_end() }
}
