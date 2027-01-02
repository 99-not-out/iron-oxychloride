// std::ptr: raw pointers. One is to a place here, and no address, until its
// address is asked for (docs/adr/0037).

use crate::clone::Clone;
use crate::cmp::{Eq, Ord, PartialEq, PartialOrd};
use crate::fmt::{Debug, Pointer};
use crate::hash::{Hash, Hasher};
use crate::convert::From;
use crate::marker::Copy;
use crate::mem;

macro_rules! of_pointers {
    ($($trait:ident),+) => {$(
        impl<T: ?Sized> $trait for *const T {}
        impl<T: ?Sized> $trait for *mut T {}
    )+};
}
of_pointers!(Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Debug, Pointer);

pub fn null<T>() -> *const T;
pub fn null_mut<T>() -> *mut T;
pub fn dangling<T>() -> *const T;
pub fn dangling_mut<T>() -> *mut T;
pub fn without_provenance<T>(address: usize) -> *const T;
pub fn without_provenance_mut<T>(address: usize) -> *mut T;
pub fn with_exposed_provenance<T>(address: usize) -> *const T;
pub fn with_exposed_provenance_mut<T>(address: usize) -> *mut T;
pub fn from_ref<T: ?Sized>(to: &T) -> *const T;
pub fn from_mut<T: ?Sized>(to: &mut T) -> *mut T;

#[lisp = "pointer-same-p"]
pub fn eq<T: ?Sized>(a: *const T, b: *const T) -> bool;
#[lisp = "pointer-same-p"]
pub fn addr_eq<T: ?Sized, U: ?Sized>(a: *const T, b: *const U) -> bool;
pub fn fn_addr_eq<T, U>(f: T, g: U) -> bool;
pub fn hash<T: ?Sized, S: Hasher>(pointer: *const T, into: &mut S);

pub unsafe fn read<T>(from: *const T) -> T;
pub unsafe fn read_unaligned<T>(from: *const T) -> T;
pub unsafe fn read_volatile<T>(from: *const T) -> T;
pub unsafe fn write<T>(to: *mut T, value: T);
pub unsafe fn write_unaligned<T>(to: *mut T, value: T);
pub unsafe fn write_volatile<T>(to: *mut T, value: T);
pub unsafe fn replace<T>(at: *mut T, value: T) -> T;
pub unsafe fn swap<T>(a: *mut T, b: *mut T);
pub unsafe fn swap_nonoverlapping<T>(a: *mut T, b: *mut T, count: usize);
pub unsafe fn copy<T>(from: *const T, to: *mut T, count: usize);
pub unsafe fn copy_nonoverlapping<T>(from: *const T, to: *mut T, count: usize);
pub unsafe fn drop_in_place<T: ?Sized>(at: *mut T);
pub unsafe fn write_bytes<T>(to: *mut T, byte: u8, count: usize);
pub fn slice_from_raw_parts<T>(start: *const T, len: usize) -> *const [T];
pub fn slice_from_raw_parts_mut<T>(start: *mut T, len: usize) -> *mut [T];

// What a `*const T` and a `*mut T` both have. (A step goes to the next T, and
// what is `wrapping` may end up where nothing is, as any may here: it is
// looking there that is an error.)
// (An address to be divided, which any pointer has: `addr` gives none of a
// part of a text.)
fn measured<T>(at: *const T) -> usize;

macro_rules! pointers {
    ($($kind:ident)+) => {$(
        impl<T: ?Sized> *$kind T {
            #[lisp = "pointer-null-p"]
            pub fn is_null(self) -> bool;
            pub fn cast<U>(self) -> *$kind U;
            pub fn addr(self) -> usize;
            pub fn expose_provenance(self) -> usize;
            pub unsafe fn as_ref<'a>(self) -> Option<&'a T>;
        }
        impl<T> *$kind T {
            pub unsafe fn add(self, count: usize) -> *$kind T;
            pub unsafe fn sub(self, count: usize) -> *$kind T;
            pub unsafe fn offset(self, count: isize) -> *$kind T;
            pub fn wrapping_add(self, count: usize) -> *$kind T;
            pub fn wrapping_sub(self, count: usize) -> *$kind T;
            pub fn wrapping_offset(self, count: isize) -> *$kind T;
            pub unsafe fn offset_from(self, origin: *const T) -> isize;
            pub unsafe fn read(self) -> T;
            pub unsafe fn read_unaligned(self) -> T;
            pub unsafe fn read_volatile(self) -> T;
            pub unsafe fn copy_to(self, to: *mut T, count: usize);
            pub unsafe fn copy_to_nonoverlapping(self, to: *mut T, count: usize);
            pub unsafe fn byte_add(self, count: usize) -> *$kind T {
                self.cast::<u8>().wrapping_add(count).cast()
            }
            pub unsafe fn byte_sub(self, count: usize) -> *$kind T {
                self.cast::<u8>().wrapping_sub(count).cast()
            }
            pub unsafe fn byte_offset(self, count: isize) -> *$kind T {
                self.cast::<u8>().wrapping_offset(count).cast()
            }
            pub unsafe fn byte_offset_from<U>(self, origin: *const U) -> isize {
                unsafe { self.cast::<u8>().offset_from(origin.cast::<u8>()) }
            }
            pub fn is_aligned(self) -> bool { measured(self as *const T) % mem::align_of::<T>() == 0 }
            pub fn align_offset(self, align: usize) -> usize {
                let size = mem::size_of::<T>().max(1);
                let past = measured(self as *const T) % align;
                if past == 0 {
                    0
                } else if (align - past) % size == 0 {
                    (align - past) / size
                } else {
                    usize::MAX
                }
            }
        }
        impl<T> *$kind [T] {
            pub fn len(self) -> usize;
            pub fn is_empty(self) -> bool;
        }
    )+};
}
pointers!(const mut);

impl<T: ?Sized> *const T {
    pub fn cast_mut(self) -> *mut T;
}
impl<T: ?Sized> *mut T {
    pub fn cast_const(self) -> *const T;
    pub unsafe fn as_mut<'a>(self) -> Option<&'a mut T>;
    pub unsafe fn drop_in_place(self);
}
impl<T> *mut T {
    pub unsafe fn write(self, value: T);
    pub unsafe fn write_unaligned(self, value: T);
    pub unsafe fn write_volatile(self, value: T);
    pub unsafe fn write_bytes(self, byte: u8, count: usize);
    pub unsafe fn replace(self, value: T) -> T;
    pub unsafe fn swap(self, with: *mut T);
    pub unsafe fn copy_from(self, from: *const T, count: usize);
    pub unsafe fn copy_from_nonoverlapping(self, from: *const T, count: usize);
}

// A `*mut T` that is not null.
pub struct NonNull<T: ?Sized> {
    pointer: *const T,
}

impl<T: ?Sized> Clone for NonNull<T> {}
impl<T: ?Sized> Copy for NonNull<T> {}
impl<T: ?Sized> PartialEq for NonNull<T> {}
impl<T: ?Sized> Eq for NonNull<T> {}
impl<T: ?Sized> PartialOrd for NonNull<T> {}
impl<T: ?Sized> Ord for NonNull<T> {}
impl<T: ?Sized> Hash for NonNull<T> {}
impl<T: ?Sized> Debug for NonNull<T> {}
impl<T: ?Sized> Pointer for NonNull<T> {}
impl<T: ?Sized> From<&T> for NonNull<T> {}
impl<T: ?Sized> From<&mut T> for NonNull<T> {}

impl<T: ?Sized> NonNull<T> {
    pub fn new(pointer: *mut T) -> Option<Self> {
        if pointer.is_null() { None } else { Some(NonNull { pointer }) }
    }
    pub unsafe fn new_unchecked(pointer: *mut T) -> Self { NonNull { pointer } }
    pub fn from_ref(to: &T) -> Self { NonNull { pointer: to } }
    pub fn from_mut(to: &mut T) -> Self { NonNull { pointer: to } }
    pub fn as_ptr(self) -> *mut T { self.pointer.cast_mut() }
    pub unsafe fn as_ref<'a>(&self) -> &'a T { unsafe { &*self.pointer } }
    pub unsafe fn as_mut<'a>(&mut self) -> &'a mut T { unsafe { &mut *self.as_ptr() } }
    pub fn cast<U>(self) -> NonNull<U> { NonNull { pointer: self.pointer.cast() } }
    pub unsafe fn drop_in_place(self) { unsafe { self.as_ptr().drop_in_place() } }
}
impl<T> NonNull<[T]> {
    pub fn len(self) -> usize { self.pointer.len() }
    pub fn is_empty(self) -> bool { self.pointer.is_empty() }
}

impl<T> NonNull<T> {
    pub fn dangling() -> Self { NonNull { pointer: dangling() } }
    pub unsafe fn add(self, count: usize) -> Self {
        NonNull { pointer: self.pointer.wrapping_add(count) }
    }
    pub unsafe fn sub(self, count: usize) -> Self {
        NonNull { pointer: self.pointer.wrapping_sub(count) }
    }
    pub unsafe fn offset(self, count: isize) -> Self {
        NonNull { pointer: self.pointer.wrapping_offset(count) }
    }
    pub unsafe fn offset_from(self, origin: NonNull<T>) -> isize {
        unsafe { self.pointer.offset_from(origin.pointer) }
    }
    pub unsafe fn read(self) -> T { unsafe { self.pointer.read() } }
    pub unsafe fn write(self, value: T) { unsafe { self.as_ptr().write(value) } }
    pub unsafe fn replace(self, value: T) -> T { unsafe { self.as_ptr().replace(value) } }
    pub unsafe fn swap(self, with: NonNull<T>) { unsafe { self.as_ptr().swap(with.as_ptr()) } }
}
