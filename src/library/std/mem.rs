// std::mem: what is done with the place that a value has.

#[lisp = "swap-values"]
pub fn swap<T>(a: &mut T, b: &mut T);
pub fn replace<T>(place: &mut T, value: T) -> T;
pub fn take<T: Default>(place: &mut T) -> T;
pub fn drop<T>(value: T);
pub fn size_of<T>() -> usize;
pub fn size_of_val<T: ?Sized>(value: &T) -> usize;
pub fn align_of<T>() -> usize;
pub fn align_of_val<T: ?Sized>(value: &T) -> usize;

unsupported! {
    type Discriminant, DropGuard, ManuallyDrop, MaybeUninit;
    fn align_of_val_raw, conjure_zst, discriminant, forget, min_align_of, min_align_of_val,
       needs_drop, offset_of, size_of_val_raw, transmute, transmute_copy, uninitialized, zeroed;
}
