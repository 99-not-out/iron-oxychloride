// std::rc: an Rc, and its weak half.

use crate::borrow::Borrow;
use crate::ffi::CStr;
use crate::fmt::{Debug, Display};
use crate::hash::Hash;
use crate::mem;
use crate::ops::Deref;
use crate::pin::Pin;

#[lisp = "rc"]
pub struct Rc<T: ?Sized>;
#[lisp = "weak"]
pub struct Weak<T: ?Sized>;

counted!(Rc, Weak);

pointer!(Rc);
impl<T: ?Sized> Clone for Rc<T> {}
impl Default for Rc<str> {}
impl Default for Rc<CStr> {}
impl<T> Default for Rc<[T]> {}
holding!(Rc);
impl<T: ?Sized> From<Box<T>> for Rc<T> {}
impl<T: ?Sized> Deref for Rc<T> { type Target = T; }

impl<T: ?Sized> Debug for Weak<T> {}
impl<T: ?Sized> Clone for Weak<T> {}
impl<T> Default for Weak<T> {}
