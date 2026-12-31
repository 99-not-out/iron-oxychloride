// std::mem: what is done with the place that a value has.

use crate::fmt::Debug;
use crate::hash::Hash;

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

unsupported! {
    type DropGuard, ManuallyDrop, MaybeUninit;
    fn align_of_val_raw, conjure_zst, min_align_of, min_align_of_val, offset_of,
       size_of_val_raw, transmute, transmute_copy, uninitialized, zeroed;
}
