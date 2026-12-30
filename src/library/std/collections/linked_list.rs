// std::collections::linked_list

use crate::fmt::Debug;
use crate::hash::Hash;

#[lisp = "linked-list"]
pub struct LinkedList<T>;

impl<T> LinkedList<T> {
    #[lisp = "make-vec"]
    pub fn new() -> LinkedList<T>;

    pub fn len(&self) -> usize;
    pub fn is_empty(&self) -> bool;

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

    pub fn contains(&self, wanted: &T) -> bool
    where
        T: PartialEq;
    #[lisp = "vec-iter"]
    pub fn iter(&self) -> impl Iterator<Item = &T>;
    pub fn iter_mut(&mut self) -> impl Iterator<Item = &mut T>;
    pub fn append(&mut self, other: &mut LinkedList<T>);
    #[lisp = "linked-list-split-off"]
    pub fn split_off(&mut self, at: usize) -> LinkedList<T>;
    pub fn clear(&mut self);
}

lifted!(Debug, Clone, PartialEq, Eq, PartialOrd, Ord, Hash of LinkedList);
whatever!(Default whatever LinkedList);
impl<T, const N: usize> From<[T; N]> for LinkedList<T> {}
grown!(LinkedList);

iterators!(Iter, IntoIter);
unsupported! { type ExtractIf, IterMut; }
