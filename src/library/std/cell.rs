// std::cell: the cells, and what a RefCell lends.

use crate::error::Error;
use crate::fmt::{Debug, Display};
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
impl<T: ?Sized> Cell<T> {
    pub fn get_mut(&mut self) -> &mut T;
}
impl<T: Copy> Cell<T> {
    pub fn get(&self) -> T;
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
}
impl<T: ?Sized> RefCell<T> {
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
lifted!(Debug, Display of Ref);
lifted!(Debug, Display of RefMut);
holding!(Cell, RefCell, OnceCell, LazyCell);

impl<T: ?Sized> Deref for Ref<T> { type Target = T; }
impl<T: ?Sized> Deref for RefMut<T> { type Target = T; }
impl<T: ?Sized> DerefMut for RefMut<T> {}
impl<T> Deref for LazyCell<T> { type Target = T; }
impl<T> DerefMut for LazyCell<T> {}

implement!(Display, Debug for BorrowError, BorrowMutError);
implement!(Error for BorrowError, BorrowMutError);

unsupported! { type UnsafeCell; }
