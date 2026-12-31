// std::mem: what is done with the place that a value has.

use crate::fmt::Debug;
use crate::hash::Hash;
use crate::ops::{Deref, DerefMut};

#[lisp = "swap-values"]
pub fn swap<T>(a: &mut T, b: &mut T);
pub fn replace<T>(place: &mut T, value: T) -> T;
pub fn take<T: Default>(place: &mut T) -> T;
pub fn drop<T>(value: T);
pub fn forget<T>(value: T);
pub fn size_of<T>() -> usize;
pub fn size_of_val<T: ?Sized>(value: &T) -> usize;
pub fn align_of<T>() -> usize;
pub fn align_of_val<T: ?Sized>(value: &T) -> usize;
pub fn needs_drop<T: ?Sized>() -> bool;

// which variant of its enum a value is
#[lisp = "discriminant"]
pub struct Discriminant<T>;
whatever!(Debug, Clone, Copy, PartialEq, Eq, Hash whatever Discriminant);
pub fn discriminant<T>(value: &T) -> Discriminant<T>;

// A value that is not dropped with its owner. (It is that value here, and
// so is whatever it stands for.)
#[lisp = "manually-drop"]
pub struct ManuallyDrop<T: ?Sized>;

impl<T> ManuallyDrop<T> {
    pub fn new(value: T) -> ManuallyDrop<T>;
    pub fn into_inner(kept: ManuallyDrop<T>) -> T;
    pub unsafe fn take(kept: &mut ManuallyDrop<T>) -> T;
}
impl<T: ?Sized> ManuallyDrop<T> {
    pub unsafe fn drop(kept: &mut ManuallyDrop<T>);
}
impl<T: Copy + ?Sized> Copy for ManuallyDrop<T> {}
impl<T: Clone + ?Sized> Clone for ManuallyDrop<T> {}
impl<T: Debug + ?Sized> Debug for ManuallyDrop<T> {}
impl<T: Default + ?Sized> Default for ManuallyDrop<T> {}
impl<T: PartialEq + ?Sized> PartialEq for ManuallyDrop<T> {}
impl<T: Eq + ?Sized> Eq for ManuallyDrop<T> {}
impl<T: PartialOrd + ?Sized> PartialOrd for ManuallyDrop<T> {}
impl<T: Ord + ?Sized> Ord for ManuallyDrop<T> {}
impl<T: Hash + ?Sized> Hash for ManuallyDrop<T> {}
impl<T: ?Sized> Deref for ManuallyDrop<T> { type Target = T; }
impl<T: ?Sized> DerefMut for ManuallyDrop<T> {}

// A place for a value, which may have none yet.
#[lisp = "maybe-uninit"]
pub struct MaybeUninit<T>;

impl<T> MaybeUninit<T> {
    pub fn new(value: T) -> MaybeUninit<T>;
    pub fn uninit() -> MaybeUninit<T>;
    pub fn zeroed() -> MaybeUninit<T>;
    pub fn write(&mut self, value: T) -> &mut T;
    pub fn as_ptr(&self) -> *const T;
    pub fn as_mut_ptr(&mut self) -> *mut T;
    pub unsafe fn assume_init(self) -> T;
    pub unsafe fn assume_init_read(&self) -> T;
    pub unsafe fn assume_init_ref(&self) -> &T;
    pub unsafe fn assume_init_mut(&mut self) -> &mut T;
    pub unsafe fn assume_init_drop(&mut self);
}
impl<T: Copy> Copy for MaybeUninit<T> {}
impl<T: Copy> Clone for MaybeUninit<T> {}
impl<T> Debug for MaybeUninit<T> {}

pub unsafe fn zeroed<T>() -> T;
pub unsafe fn transmute<Src, Dst>(value: Src) -> Dst;
pub unsafe fn transmute_copy<Src, Dst>(value: &Src) -> Dst;

unsupported! {
    type DropGuard;
    fn align_of_val_raw, conjure_zst, min_align_of, min_align_of_val, offset_of,
       size_of_val_raw, uninitialized;
}
