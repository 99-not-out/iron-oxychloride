// std::any: what anything is.

use crate::boxed::Box;
use crate::fmt::Debug;
use crate::hash::Hash;

pub trait Any: 'static {
    #[provided]
    fn type_id(&self) -> TypeId;
}

impl<T: ?Sized> Any for T {}
// (shown as `Any { .. }`, whatever it is)
implement!(Debug for dyn Any);

// A type, to be compared with another.
#[lisp = "type-id"]
pub struct TypeId;

implement!(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash for TypeId);

impl TypeId {
    pub fn of<T: ?Sized + 'static>() -> TypeId;
}

// What is behind a trait object, where it is of the type that is asked for.
// (A `dyn Any + Send` is a `dyn Any` here.)
impl dyn Any {
    pub fn is<T: Any>(&self) -> bool;
    pub fn downcast_ref<T: Any>(&self) -> Option<&T>;
    pub fn downcast_mut<T: Any>(&mut self) -> Option<&mut T>;
}
impl Box<dyn Any> {
    pub fn downcast<T: Any>(self) -> Result<Box<T>, Box<dyn Any>>;
}

// What a type is called: see src/library/type-names.lisp.
pub fn type_name<T: ?Sized>() -> &'static str;
pub fn type_name_of_val<T: ?Sized>(value: &T) -> &'static str;
