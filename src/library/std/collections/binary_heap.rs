// std::collections::binary_heap

use crate::fmt::Debug;

#[lisp = "binary-heap"]
pub struct BinaryHeap<T>;

// What puts things in order asks for an order,
impl<T: Ord> BinaryHeap<T> {
    pub fn push(&mut self, item: T);
    pub fn pop(&mut self) -> Option<T>;
    pub fn append(&mut self, other: &mut BinaryHeap<T>);
    pub fn retain<F: FnMut(&T) -> bool>(&mut self, keep: F);
    pub fn into_sorted_vec(self) -> Vec<T>;
}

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
    pub fn shrink_to(&mut self, least: usize);
    pub fn shrink_to_fit(&mut self);
}

impl<T: Debug> Debug for BinaryHeap<T> {}
impl<T: Clone> Clone for BinaryHeap<T> {}
impl<T: Ord> Default for BinaryHeap<T> {}
impl<T: Ord> From<Vec<T>> for BinaryHeap<T> {}
impl<T: Ord, const N: usize> From<[T; N]> for BinaryHeap<T> {}
grown_in_order!(BinaryHeap);

iterators!(Iter, IntoIter);
unsupported! { type Drain, PeekMut; }
