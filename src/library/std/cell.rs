// std::cell: the cells, and what a RefCell lends.

use crate::error::Error;
use crate::fmt::{Debug, Display};
use crate::mem;
use crate::ops::{Deref, DerefMut};

#[lisp = "cell"]
pub struct Cell<T: ?Sized>;
#[lisp = "ref-cell"]
pub struct RefCell<T: ?Sized>;
#[lisp = "cell-ref"]
pub struct Ref<'b, T: ?Sized>;
#[lisp = "cell-mut"]
pub struct RefMut<'b, T: ?Sized>;
#[lisp = "once-cell"]
pub struct OnceCell<T>;
#[lisp = "lazy-cell"]
pub struct LazyCell<T>;
#[lisp = "borrow-error"]
pub struct BorrowError;
#[lisp = "borrow-mut-error"]
pub struct BorrowMutError;

impl<T> Cell<T> {
    #[lisp = "make-ref-cell"]
    pub fn new(value: T) -> Cell<T>;
    pub fn set(&self, value: T);
    pub fn replace(&self, value: T) -> T;
    pub fn swap(&self, other: &Cell<T>);
    #[lisp = "ref-cell-value"]
    pub fn into_inner(self) -> T;
}
// (the one cell that looks at nothing: what is in it is come to by a pointer)
#[lisp = "unsafe-cell"]
pub struct UnsafeCell<T: ?Sized>;
impl<T> UnsafeCell<T> {
    #[lisp = "make-ref-cell"]
    pub fn new(value: T) -> UnsafeCell<T>;
    #[lisp = "ref-cell-value"]
    pub fn into_inner(self) -> T;
}
impl<T: ?Sized> UnsafeCell<T> {
    pub fn get(&self) -> *mut T;
    pub fn get_mut(&mut self) -> &mut T;
}
impl<T: ?Sized> Debug for UnsafeCell<T> {}
impl<T: Default> Default for UnsafeCell<T> {}
impl<T> From<T> for UnsafeCell<T> {}

impl<T: ?Sized> Cell<T> {
    pub fn as_ptr(&self) -> *mut T;
    pub fn get_mut(&mut self) -> &mut T;
}
impl<T: Copy> Cell<T> {
    pub fn get(&self) -> T;
    pub fn update(&self, change: impl FnOnce(T) -> T) { self.set(change(self.get())) }
}
impl<T: Default> Cell<T> {
    pub fn take(&self) -> T;
}

impl<T> RefCell<T> {
    #[lisp = "make-ref-cell"]
    pub fn new(value: T) -> RefCell<T>;
    #[lisp = "ref-cell-replace"]
    pub fn replace(&self, value: T) -> T;
    #[lisp = "ref-cell-swap"]
    pub fn swap(&self, other: &RefCell<T>);
    #[lisp = "ref-cell-value"]
    pub fn into_inner(self) -> T;
    pub fn replace_with<F: FnOnce(&mut T) -> T>(&self, make: F) -> T {
        let mut held = self.borrow_mut();
        let new = make(&mut held);
        mem::replace(&mut *held, new)
    }
}
impl<T: ?Sized> RefCell<T> {
    pub fn as_ptr(&self) -> *mut T;
    #[lisp = "cell-borrow"]
    pub fn borrow(&self) -> Ref<'_, T>;
    #[lisp = "cell-borrow-mut"]
    pub fn borrow_mut(&self) -> RefMut<'_, T>;
    #[lisp = "cell-try-borrow"]
    pub fn try_borrow(&self) -> Result<Ref<'_, T>, BorrowError>;
    #[lisp = "cell-try-borrow-mut"]
    pub fn try_borrow_mut(&self) -> Result<RefMut<'_, T>, BorrowMutError>;
    pub fn get_mut(&mut self) -> &mut T;
}
impl<T: Default> RefCell<T> {
    pub fn take(&self) -> T;
}

// A part of what is lent, lent on: the borrow is over when the last of the
// guards that were made of the first one is dropped.
impl<'b, T: ?Sized> Ref<'b, T> {
    pub fn clone(orig: &Ref<'b, T>) -> Ref<'b, T>;
    pub fn map<U: ?Sized, F>(orig: Ref<'b, T>, part: F) -> Ref<'b, U>
    where
        F: FnOnce(&T) -> &U;
    pub fn filter_map<U: ?Sized, F>(orig: Ref<'b, T>, part: F) -> Result<Ref<'b, U>, Ref<'b, T>>
    where
        F: FnOnce(&T) -> Option<&U>;
    pub fn map_split<U: ?Sized, V: ?Sized, F>(orig: Ref<'b, T>, parts: F) -> (Ref<'b, U>, Ref<'b, V>)
    where
        F: FnOnce(&T) -> (&U, &V);
}
impl<'b, T: ?Sized> RefMut<'b, T> {
    pub fn map<U: ?Sized, F>(orig: RefMut<'b, T>, part: F) -> RefMut<'b, U>
    where
        F: FnOnce(&mut T) -> &mut U;
    pub fn filter_map<U: ?Sized, F>(orig: RefMut<'b, T>, part: F) -> Result<RefMut<'b, U>, RefMut<'b, T>>
    where
        F: FnOnce(&mut T) -> Option<&mut U>;
    pub fn map_split<U: ?Sized, V: ?Sized, F>(orig: RefMut<'b, T>, parts: F) -> (RefMut<'b, U>, RefMut<'b, V>)
    where
        F: FnOnce(&mut T) -> (&mut U, &mut V);
}

filled_once!(OnceCell);
made_when_looked_at!(LazyCell);

impl<T: Copy + Debug> Debug for Cell<T> {}
impl<T: Copy> Clone for Cell<T> {}
impl<T: Default> Default for Cell<T> {}
impl<T: PartialEq + Copy> PartialEq for Cell<T> {}
impl<T: Eq + Copy> Eq for Cell<T> {}
impl<T: PartialOrd + Copy> PartialOrd for Cell<T> {}
impl<T: Ord + Copy> Ord for Cell<T> {}

lifted!(Debug, Clone, Default, PartialEq, Eq, PartialOrd, Ord of RefCell);
lifted!(Debug, Clone, PartialEq, Eq of OnceCell);
whatever!(Default whatever OnceCell);
lifted!(Debug, Default of LazyCell);
guarding!(Ref, RefMut);
holding!(Cell, RefCell, OnceCell, LazyCell);

impl<T: ?Sized> Deref for Ref<T> { type Target = T; }
impl<T: ?Sized> Deref for RefMut<T> { type Target = T; }
impl<T: ?Sized> DerefMut for RefMut<T> {}
impl<T> Deref for LazyCell<T> { type Target = T; }
impl<T> DerefMut for LazyCell<T> {}

implement!(Display, Debug for BorrowError, BorrowMutError);
implement!(Error for BorrowError, BorrowMutError);

