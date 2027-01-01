// std::pin: a pointer that promises that what it points to stays where it is.
// Nothing moves here that a program could notice, so a Pin is, at run time,
// the pointer that it was made of.

use crate::boxed::Box;
use crate::fmt::{Debug, Display, Pointer};
use crate::hash::{Hash, Hasher};
use crate::ops::{Deref, DerefMut};
use crate::rc::Rc;
use crate::sync::Arc;

#[lisp = "pin"]
pub struct Pin<Ptr>;

impl<Ptr: Deref> Pin<Ptr> {
    pub fn new(pointer: Ptr) -> Pin<Ptr>;
    pub unsafe fn new_unchecked(pointer: Ptr) -> Pin<Ptr>;
    pub fn into_inner(pin: Pin<Ptr>) -> Ptr;
    pub unsafe fn into_inner_unchecked(pin: Pin<Ptr>) -> Ptr;
    pub fn as_ref(&self) -> Pin<&Ptr::Target> { unsafe { Pin::new_unchecked(&**self) } }
}
impl<Ptr: DerefMut> Pin<Ptr> {
    pub fn as_mut(&mut self) -> Pin<&mut Ptr::Target> { unsafe { Pin::new_unchecked(&mut **self) } }
    pub fn as_deref_mut(self: Pin<&mut Pin<Ptr>>) -> Pin<&mut Ptr::Target> {
        unsafe { self.get_unchecked_mut() }.as_mut()
    }
    pub fn set(&mut self, value: Ptr::Target)
    where
        Ptr::Target: Sized,
    {
        **self = value;
    }
}
impl<'a, T: ?Sized> Pin<&'a T> {
    pub fn get_ref(self) -> &'a T { unsafe { Pin::into_inner_unchecked(self) } }
    pub unsafe fn map_unchecked<U: ?Sized, F: FnOnce(&T) -> &U>(self, part: F) -> Pin<&'a U> {
        unsafe { Pin::new_unchecked(part(self.get_ref())) }
    }
}
impl<'a, T: ?Sized> Pin<&'a mut T> {
    pub fn into_ref(self) -> Pin<&'a T> { unsafe { Pin::new_unchecked(self.get_unchecked_mut()) } }
    pub fn get_mut(self) -> &'a mut T
    where
        T: Unpin,
    {
        unsafe { Pin::into_inner_unchecked(self) }
    }
    pub unsafe fn get_unchecked_mut(self) -> &'a mut T { unsafe { Pin::into_inner_unchecked(self) } }
    pub unsafe fn map_unchecked_mut<U: ?Sized, F: FnOnce(&mut T) -> &mut U>(self, part: F) -> Pin<&'a mut U> {
        unsafe { Pin::new_unchecked(part(self.get_unchecked_mut())) }
    }
}

impl<Ptr: Copy> Copy for Pin<Ptr> {}
impl<Ptr: Clone> Clone for Pin<Ptr> {}
impl<Ptr: Debug> Debug for Pin<Ptr> {}
impl<Ptr: Display> Display for Pin<Ptr> {}
impl<Ptr: Pointer> Pointer for Pin<Ptr> {}
impl<Ptr: Deref, Q: Deref> PartialEq<Pin<Q>> for Pin<Ptr> where Ptr::Target: PartialEq<Q::Target> {}
impl<Ptr: Deref> Eq for Pin<Ptr> where Ptr::Target: Eq {}
impl<Ptr: Deref, Q: Deref> PartialOrd<Pin<Q>> for Pin<Ptr> where Ptr::Target: PartialOrd<Q::Target> {}
impl<Ptr: Deref> Ord for Pin<Ptr> where Ptr::Target: Ord {}
impl<Ptr: Deref> Hash for Pin<Ptr> where Ptr::Target: Hash {}
impl<Ptr: Deref> Deref for Pin<Ptr> { type Target = Ptr::Target; }
impl<Ptr: DerefMut> DerefMut for Pin<Ptr> {}
impl<T: ?Sized> From<Box<T>> for Pin<Box<T>> {}
impl<T: ?Sized> Default for Pin<Box<T>> where Box<T>: Default {}
impl<T: ?Sized> Default for Pin<Rc<T>> where Rc<T>: Default {}
impl<T: ?Sized> Default for Pin<Arc<T>> where Arc<T>: Default {}
