// std::vec: a Vec.

use crate::borrow::{Borrow, BorrowMut};
use crate::collections::{BinaryHeap, TryReserveError, VecDeque};
use crate::ffi::CString;
use crate::fmt::Debug;
use crate::hash::Hash;
use crate::io::Write;
use crate::mem::{ManuallyDrop, MaybeUninit};
use crate::ops::{Deref, DerefMut, Index, IndexMut, RangeBounds};
use crate::slice::SliceIndex;

#[lisp = "vec"]
pub struct Vec<T>;
// (what `into_iter` gives: an iterator, as every iterator is here)
#[lisp = "iter"]
pub struct IntoIter<T>;

impl<T> IntoIter<T> {
    #[lisp = "iter-items-left"]
    pub fn as_slice(&self) -> &[T];
}

// What a Vec has and a slice has not. The rest of it, `first`, `iter` and
// `sort`, is in slice.rs, where a Vec finds it.
impl<T> Vec<T> {
    #[lisp = "make-vec"]
    pub fn new() -> Vec<T>;
    #[lisp = "make-vec"]
    pub fn with_capacity(most: usize) -> Vec<T>;

    pub fn len(&self) -> usize;
    pub fn is_empty(&self) -> bool;
    pub fn as_slice(&self) -> &[T];
    pub fn as_mut_slice(&mut self) -> &mut [T];
    pub fn leak<'a>(self) -> &'a mut [T];
    pub fn into_boxed_slice(self) -> Box<[T]> { Box::from(self) }

    // one at a time
    #[lisp = "vec-push"]
    pub fn push(&mut self, item: T);
    #[lisp = "vec-pop"]
    pub fn pop(&mut self) -> Option<T>;
    #[lisp = "vec-insert"]
    pub fn insert(&mut self, at: usize, item: T);
    #[lisp = "vec-remove"]
    pub fn remove(&mut self, at: usize) -> T;
    #[lisp = "vec-swap-remove"]
    pub fn swap_remove(&mut self, at: usize) -> T;

    // many at once
    pub fn append(&mut self, other: &mut Vec<T>);
    #[lisp = "vec-drain"]
    pub fn drain<R: RangeBounds<usize>>(&mut self, range: R) -> impl Iterator<Item = T> + '_;
    pub fn extract_if<F: FnMut(&mut T) -> bool, R: RangeBounds<usize>>(&mut self, range: R, passes: F) -> ExtractIf<'_, T, F>;
    #[lisp = "vec-splice"]
    pub fn splice<R: RangeBounds<usize>, I: IntoIterator<Item = T>>(&mut self, range: R, instead: I) -> impl Iterator<Item = T> + '_;
    #[lisp = "vec-split-off"]
    pub fn split_off(&mut self, at: usize) -> Vec<T>;
    pub fn retain<F: FnMut(&T) -> bool>(&mut self, keep: F);
    pub fn retain_mut<F: FnMut(&mut T) -> bool>(&mut self, keep: F);
    pub fn dedup_by<F: FnMut(&mut T, &mut T) -> bool>(&mut self, same: F);
    pub fn dedup_by_key<F: FnMut(&mut T) -> K, K: PartialEq>(&mut self, mut key: F) {
        self.dedup_by(|item, before| key(item) == key(before))
    }
    pub fn truncate(&mut self, len: usize);
    pub fn clear(&mut self);

    // the room that it has
    pub fn capacity(&self) -> usize;
    #[lisp = "row-start"]
    pub fn as_ptr(&self) -> *const T;
    #[lisp = "row-start"]
    pub fn as_mut_ptr(&mut self) -> *mut T;
    #[lisp = "vec-of-pointer"]
    pub unsafe fn from_raw_parts(start: *mut T, len: usize, capacity: usize) -> Vec<T>;
    pub fn into_raw_parts(self) -> (*mut T, usize, usize) {
        let mut parts = ManuallyDrop::new(self);
        (parts.as_mut_ptr(), parts.len(), parts.capacity())
    }
    #[lisp = "vec-spare"]
    pub fn spare_capacity_mut(&mut self) -> &mut [MaybeUninit<T>];
    #[lisp = "vec-set-len"]
    pub unsafe fn set_len(&mut self, len: usize);
    #[lisp = "vec-reserve"]
    pub fn reserve(&mut self, more: usize);
    #[lisp = "vec-reserve"]
    pub fn reserve_exact(&mut self, more: usize);
    #[lisp = "vec-try-reserve"]
    pub fn try_reserve(&mut self, more: usize) -> Result<(), TryReserveError>;
    #[lisp = "vec-try-reserve"]
    pub fn try_reserve_exact(&mut self, more: usize) -> Result<(), TryReserveError>;
    pub fn shrink_to(&mut self, least: usize);
    pub fn shrink_to_fit(&mut self);
}

impl<T: PartialEq> Vec<T> {
    pub fn dedup(&mut self);
}

impl<T> Vec<T> {
    // The last of them, taken off if it passes.
    pub fn pop_if(&mut self, passes: impl FnOnce(&mut T) -> bool) -> Option<T> {
        let last = self.last_mut()?;
        if passes(last) { self.pop() } else { None }
    }

    pub fn push_mut(&mut self, item: T) -> &mut T {
        self.push(item);
        self.last_mut().unwrap()
    }
    pub fn insert_mut(&mut self, at: usize, item: T) -> &mut T {
        self.insert(at, item);
        &mut self[at]
    }

    // As long as `len`: what is too much is dropped, and what is wanting made.
    pub fn resize_with<F: FnMut() -> T>(&mut self, len: usize, mut make: F) {
        self.truncate(len);
        while self.len() < len {
            self.push(make());
        }
    }
}

impl<T, const N: usize> Vec<[T; N]> {
    pub fn into_flattened(self) -> Vec<T> { self.into_iter().flatten().collect() }
}

impl<T: Clone> Vec<T> {
    pub fn extend_from_within<R: RangeBounds<usize>>(&mut self, part: R);
    pub fn resize(&mut self, len: usize, with: T);
    pub fn extend_from_slice(&mut self, more: &[T]);
}

impl<T: Debug> Debug for Vec<T> {}
impl<T: Clone> Clone for Vec<T> {}
impl<T> Default for Vec<T> {}
impl<T: PartialEq<U>, U> PartialEq<Vec<U>> for Vec<T> {}
impl<T: Eq> Eq for Vec<T> {}
impl<T: PartialOrd> PartialOrd for Vec<T> {}
impl<T: Ord> Ord for Vec<T> {}
impl<T: Hash> Hash for Vec<T> {}

impl From<&str> for Vec<u8> {}
impl From<String> for Vec<u8> {}
impl From<CString> for Vec<u8> {}
impl<T: Clone> From<&[T]> for Vec<T> {}
impl<T: Clone> From<&mut [T]> for Vec<T> {}
impl<T, const N: usize> From<[T; N]> for Vec<T> {}
impl<T: Clone, const N: usize> From<&[T; N]> for Vec<T> {}
impl<T: Clone, const N: usize> From<&mut [T; N]> for Vec<T> {}
impl<T> From<Box<[T]>> for Vec<T> {}
impl<T> From<VecDeque<T>> for Vec<T> {}
impl<T> From<BinaryHeap<T>> for Vec<T> {}
impl<T> AsRef<[T]> for Vec<T> {}
impl<T> AsRef<Vec<T>> for Vec<T> {}
impl<T> AsMut<[T]> for Vec<T> {}
impl<T> AsMut<Vec<T>> for Vec<T> {}
impl<T> Borrow<[T]> for Vec<T> {}
impl<T> BorrowMut<[T]> for Vec<T> {}
impl<T> Deref for Vec<T> { type Target = [T]; }
impl<T> DerefMut for Vec<T> {}
impl<T, I: SliceIndex<[T]>> Index<I> for Vec<T> { type Output = I::Output; }
impl<T, I: SliceIndex<[T]>> IndexMut<I> for Vec<T> {}
grown!(Vec);
// (bytes are written to one)
impl Write for Vec<u8> {}

// with an array or a slice of things that compare, on either side
impl<T: PartialEq<U>, U> PartialEq<[U]> for Vec<T> {}
impl<T: PartialEq<U>, U> PartialEq<&[U]> for Vec<T> {}
impl<T: PartialEq<U>, U> PartialEq<&mut [U]> for Vec<T> {}
impl<T: PartialEq<U>, U, const N: usize> PartialEq<[U; N]> for Vec<T> {}
impl<T: PartialEq<U>, U, const N: usize> PartialEq<&[U; N]> for Vec<T> {}
impl<T: PartialEq<U>, U> PartialEq<Vec<U>> for [T] {}
impl<T: PartialEq<U>, U> PartialEq<Vec<U>> for &[T] {}
impl<T: PartialEq<U>, U> PartialEq<Vec<U>> for &mut [T] {}

iterators! {
    Drain<'a, T> of T;
    ExtractIf<'a, T, F> of T;
}
