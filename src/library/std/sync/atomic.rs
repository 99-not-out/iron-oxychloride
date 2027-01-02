// std::sync::atomic: numbers that threads share.

use crate::fmt::Debug;
use crate::hash::Hash;

#[lisp = "atomic-bool"]
pub struct AtomicBool;
#[lisp = "atomic-i8"]
pub struct AtomicI8;
#[lisp = "atomic-i16"]
pub struct AtomicI16;
#[lisp = "atomic-i32"]
pub struct AtomicI32;
#[lisp = "atomic-i64"]
pub struct AtomicI64;
#[lisp = "atomic-isize"]
pub struct AtomicIsize;
#[lisp = "atomic-u8"]
pub struct AtomicU8;
#[lisp = "atomic-u16"]
pub struct AtomicU16;
#[lisp = "atomic-u32"]
pub struct AtomicU32;
#[lisp = "atomic-u64"]
pub struct AtomicU64;
#[lisp = "atomic-usize"]
pub struct AtomicUsize;

// How strictly one thread sees what another did. (All of them are the
// strictest here.)
#[lisp = "atomic-ordering"]
pub enum Ordering {
    Relaxed,
    Release,
    Acquire,
    AcqRel,
    SeqCst,
}

// What all of them have, each of what it holds.
macro_rules! atomic {
    ($($name:ident of $held:ty),+) => {$(
        impl $name {
            #[lisp = "make-atomic"]
            pub fn new(value: $held) -> $name;
            #[lisp = "atomic-load"]
            pub fn load(&self, order: Ordering) -> $held;
            #[lisp = "atomic-store"]
            pub fn store(&self, value: $held, order: Ordering);
            #[lisp = "atomic-swap"]
            pub fn swap(&self, value: $held, order: Ordering) -> $held;
            #[lisp = "atomic-compare-exchange"]
            pub fn compare_exchange(&self, current: $held, new: $held, done: Ordering,
                                    failed: Ordering) -> Result<$held, $held>;
            #[lisp = "atomic-compare-exchange"]
            pub fn compare_exchange_weak(&self, current: $held, new: $held, done: Ordering,
                                         failed: Ordering) -> Result<$held, $held>;
            #[lisp = "atomic-fetch-update"]
            pub fn fetch_update<F>(&self, done: Ordering, read: Ordering, change: F)
                -> Result<$held, $held>
            where
                F: FnMut($held) -> Option<$held>;
            #[lisp = "atomic-value"]
            pub fn into_inner(self) -> $held;
            pub fn get_mut(&mut self) -> &mut $held;

            // each gives what was there
            pub fn fetch_and(&self, value: $held, order: Ordering) -> $held;
            pub fn fetch_or(&self, value: $held, order: Ordering) -> $held;
            pub fn fetch_xor(&self, value: $held, order: Ordering) -> $held;
            pub fn fetch_nand(&self, value: $held, order: Ordering) -> $held;
        }
    )+};
}
macro_rules! atomic_number {
    ($($name:ident of $held:ty),+) => {$(
        atomic!($name of $held);
        impl $name {
            pub fn fetch_add(&self, value: $held, order: Ordering) -> $held;
            pub fn fetch_sub(&self, value: $held, order: Ordering) -> $held;
            pub fn fetch_max(&self, value: $held, order: Ordering) -> $held;
            pub fn fetch_min(&self, value: $held, order: Ordering) -> $held;
        }
    )+};
}
atomic!(AtomicBool of bool);
atomic_number!(AtomicI8 of i8, AtomicI16 of i16, AtomicI32 of i32, AtomicI64 of i64,
               AtomicIsize of isize, AtomicU8 of u8, AtomicU16 of u16, AtomicU32 of u32,
               AtomicU64 of u64, AtomicUsize of usize);
impl AtomicBool {
    pub fn fetch_not(&self, order: Ordering) -> bool;
}

// A pointer that threads share.
#[lisp = "atomic-ptr"]
pub struct AtomicPtr<T>;
impl<T> AtomicPtr<T> {
    #[lisp = "make-atomic"]
    pub fn new(p: *mut T) -> AtomicPtr<T>;
    #[lisp = "atomic-load"]
    pub fn load(&self, order: Ordering) -> *mut T;
    #[lisp = "atomic-store"]
    pub fn store(&self, p: *mut T, order: Ordering);
    #[lisp = "atomic-swap"]
    pub fn swap(&self, p: *mut T, order: Ordering) -> *mut T;
    #[lisp = "atomic-pointer-exchange"]
    pub fn compare_exchange(&self, current: *mut T, new: *mut T, done: Ordering,
                            failed: Ordering) -> Result<*mut T, *mut T>;
    #[lisp = "atomic-pointer-exchange"]
    pub fn compare_exchange_weak(&self, current: *mut T, new: *mut T, done: Ordering,
                                 failed: Ordering) -> Result<*mut T, *mut T>;
    #[lisp = "atomic-fetch-update"]
    pub fn fetch_update<F>(&self, done: Ordering, read: Ordering, change: F)
        -> Result<*mut T, *mut T>
    where
        F: FnMut(*mut T) -> Option<*mut T>;
    #[lisp = "atomic-value"]
    pub fn into_inner(self) -> *mut T;
    pub fn get_mut(&mut self) -> &mut *mut T;
}
impl<T> Debug for AtomicPtr<T> {}
impl<T> crate::fmt::Pointer for AtomicPtr<T> {}
impl<T> Default for AtomicPtr<T> {}
impl<T> From<*mut T> for AtomicPtr<T> {}

implement!(Debug, Default for AtomicBool, AtomicI8, AtomicI16, AtomicI32, AtomicI64, AtomicIsize,
           AtomicU8, AtomicU16, AtomicU32, AtomicU64, AtomicUsize);
implement!(Debug, Clone, Copy, PartialEq, Eq, Hash for Ordering);

impl From<bool> for AtomicBool {}
impl From<i8> for AtomicI8 {}
impl From<i16> for AtomicI16 {}
impl From<i32> for AtomicI32 {}
impl From<i64> for AtomicI64 {}
impl From<isize> for AtomicIsize {}
impl From<u8> for AtomicU8 {}
impl From<u16> for AtomicU16 {}
impl From<u32> for AtomicU32 {}
impl From<u64> for AtomicU64 {}
impl From<usize> for AtomicUsize {}

// (how one of a static was begun before `new` could be called there)
pub const ATOMIC_BOOL_INIT: AtomicBool;
pub const ATOMIC_ISIZE_INIT: AtomicIsize;
pub const ATOMIC_USIZE_INIT: AtomicUsize;

unsupported! { fn compiler_fence, fence, spin_loop_hint; }
