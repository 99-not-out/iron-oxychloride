// std::collections::binary_heap

use crate::collections::TryReserveError;
use crate::fmt::Debug;
use crate::ops::{Deref, DerefMut};

#[lisp = "binary-heap"]
pub struct BinaryHeap<T>;

// What puts things in order asks for an order,
impl<T: Ord> BinaryHeap<T> {
    pub fn push(&mut self, item: T);
    pub fn pop(&mut self) -> Option<T>;
    pub fn append(&mut self, other: &mut BinaryHeap<T>);
    pub fn retain<F: FnMut(&T) -> bool>(&mut self, keep: F);
    pub fn into_sorted_vec(self) -> Vec<T>;
    pub fn peek_mut(&mut self) -> Option<PeekMut<'_, T>>;
}

// The greatest, lent to be changed: it goes where it belongs then.
#[lisp = "peek-mut"]
pub struct PeekMut<'a, T>;
impl<'a, T: Ord> PeekMut<'a, T> {
    #[lisp = "peek-mut-pop"]
    pub fn pop(this: PeekMut<'a, T>) -> T;
}
impl<T: Ord + Debug> Debug for PeekMut<T> {}
impl<T: Ord> Deref for PeekMut<T> { type Target = T; }
impl<T: Ord> DerefMut for PeekMut<T> {}

// and what only looks does not.
impl<T> BinaryHeap<T> {
    #[lisp = "make-vec"]
    pub fn new() -> BinaryHeap<T>;
    #[lisp = "make-vec"]
    pub fn with_capacity(most: usize) -> BinaryHeap<T>;

    pub fn len(&self) -> usize;
    pub fn is_empty(&self) -> bool;
    #[lisp = "vec-first"]
    pub fn peek(&self) -> Option<&T>;
    #[lisp = "vec-iter"]
    pub fn iter(&self) -> impl Iterator<Item = &T>;
    pub fn as_slice(&self) -> &[T];
    pub fn into_vec(self) -> Vec<T>;
    #[lisp = "heap-drain"]
    pub fn drain(&mut self) -> impl Iterator<Item = T> + '_;
    pub fn clear(&mut self);

    pub fn capacity(&self) -> usize;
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

impl<T: Debug> Debug for BinaryHeap<T> {}
impl<T: Clone> Clone for BinaryHeap<T> {}
impl<T: Ord> Default for BinaryHeap<T> {}
impl<T: Ord> From<Vec<T>> for BinaryHeap<T> {}
impl<T: Ord, const N: usize> From<[T; N]> for BinaryHeap<T> {}
grown_in_order!(BinaryHeap);

iterators! {
    Iter<'a, T> of &'a T;
    IntoIter<T> of T;
    Drain<'a, T> of T;
}
