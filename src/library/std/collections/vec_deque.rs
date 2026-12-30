// std::collections::vec_deque

use crate::fmt::Debug;
use crate::hash::Hash;
use crate::ops::{Index, IndexMut, RangeBounds};

#[lisp = "vec-deque"]
pub struct VecDeque<T>;

impl<T> VecDeque<T> {
    #[lisp = "make-vec"]
    pub fn new() -> VecDeque<T>;
    #[lisp = "make-vec"]
    pub fn with_capacity(most: usize) -> VecDeque<T>;

    pub fn len(&self) -> usize;
    pub fn is_empty(&self) -> bool;

    // at either end
    #[lisp = "vec-first"]
    pub fn front(&self) -> Option<&T>;
    pub fn front_mut(&mut self) -> Option<&mut T>;
    #[lisp = "vec-last"]
    pub fn back(&self) -> Option<&T>;
    pub fn back_mut(&mut self) -> Option<&mut T>;
    pub fn push_front(&mut self, item: T);
    #[lisp = "vec-push"]
    pub fn push_back(&mut self, item: T);
    #[lisp = "queue-pop-front"]
    pub fn pop_front(&mut self) -> Option<T>;
    #[lisp = "vec-pop"]
    pub fn pop_back(&mut self) -> Option<T>;

    // anywhere in it
    #[lisp = "vec-get"]
    pub fn get(&self, at: usize) -> Option<&T>;
    pub fn get_mut(&mut self, at: usize) -> Option<&mut T>;
    #[lisp = "deque-insert"]
    pub fn insert(&mut self, at: usize, item: T);
    #[lisp = "deque-remove"]
    pub fn remove(&mut self, at: usize) -> Option<T>;
    #[lisp = "deque-swap-remove-front"]
    pub fn swap_remove_front(&mut self, at: usize) -> Option<T>;
    #[lisp = "deque-swap-remove-back"]
    pub fn swap_remove_back(&mut self, at: usize) -> Option<T>;
    #[lisp = "deque-swap"]
    pub fn swap(&mut self, one: usize, other: usize);
    pub fn contains(&self, wanted: &T) -> bool
    where
        T: PartialEq;
    pub fn binary_search(&self, wanted: &T) -> Result<usize, usize>
    where
        T: Ord;

    // many at once
    #[lisp = "vec-iter"]
    pub fn iter(&self) -> impl Iterator<Item = &T>;
    pub fn iter_mut(&mut self) -> impl Iterator<Item = &mut T>;
    #[lisp = "deque-range"]
    pub fn range<R: RangeBounds<usize>>(&self, range: R) -> impl Iterator<Item = &T>;
    pub fn range_mut<R: RangeBounds<usize>>(&mut self, range: R) -> impl Iterator<Item = &mut T>;
    #[lisp = "vec-drain"]
    pub fn drain<R: RangeBounds<usize>>(&mut self, range: R) -> impl Iterator<Item = T> + '_;
    pub fn append(&mut self, other: &mut VecDeque<T>);
    #[lisp = "deque-split-off"]
    pub fn split_off(&mut self, at: usize) -> VecDeque<T>;
    pub fn retain<F: FnMut(&T) -> bool>(&mut self, keep: F);
    pub fn truncate(&mut self, len: usize);
    pub fn clear(&mut self);
    #[lisp = "deque-rotate-left"]
    pub fn rotate_left(&mut self, by: usize);
    #[lisp = "deque-rotate-right"]
    pub fn rotate_right(&mut self, by: usize);

    // as a row: all of one is in one piece here, always
    pub fn as_slices(&self) -> (&[T], &[T]);
    pub fn as_mut_slices(&mut self) -> (&mut [T], &mut [T]);
    pub fn make_contiguous(&mut self) -> &mut [T];

    // the room that it has
    pub fn capacity(&self) -> usize;
    #[lisp = "vec-reserve"]
    pub fn reserve(&mut self, more: usize);
    #[lisp = "vec-reserve"]
    pub fn reserve_exact(&mut self, more: usize);
    pub fn shrink_to(&mut self, least: usize);
    pub fn shrink_to_fit(&mut self);
}

impl<T: Clone> VecDeque<T> {
    pub fn resize(&mut self, len: usize, with: T);
}

lifted!(Debug, Clone, PartialEq, Eq, PartialOrd, Ord, Hash of VecDeque);
whatever!(Default whatever VecDeque);
impl<T> From<Vec<T>> for VecDeque<T> {}
impl<T, const N: usize> From<[T; N]> for VecDeque<T> {}
grown!(VecDeque);
// (by a place)
impl<T> Index<usize> for VecDeque<T> { type Output = T; }
impl<T> IndexMut<usize> for VecDeque<T> {}

// with a Vec, an array or a slice on its right
impl<T: PartialEq<U>, U> PartialEq<Vec<U>> for VecDeque<T> {}
impl<T: PartialEq<U>, U> PartialEq<&[U]> for VecDeque<T> {}
impl<T: PartialEq<U>, U> PartialEq<&mut [U]> for VecDeque<T> {}
impl<T: PartialEq<U>, U, const N: usize> PartialEq<[U; N]> for VecDeque<T> {}
impl<T: PartialEq<U>, U, const N: usize> PartialEq<&[U; N]> for VecDeque<T> {}
impl<T: PartialEq<U>, U, const N: usize> PartialEq<&mut [U; N]> for VecDeque<T> {}

iterators!(Iter, IntoIter);
unsupported! { type Drain, IterMut; }
