// std::error

use crate::boxed::Box;
use crate::fmt::{Debug, Display};

pub trait Error: Debug + Display {
    fn source(&self) -> Option<&dyn Error> { None }
    // (known by their names)
    #[provided] #[unsupported]
    fn description(&self) -> &str;
    #[provided] #[unsupported]
    fn cause(&self) -> Option<&dyn Error>;
}

impl<T: ?Sized + Error> Error for &T {}

// What an error is, of those that it may be. (A `dyn Error + Send + Sync` is a
// `dyn Error` here.)
impl dyn Error {
    pub fn is<T: Error + 'static>(&self) -> bool;
    pub fn downcast_ref<T: Error + 'static>(&self) -> Option<&T>;
    pub fn downcast_mut<T: Error + 'static>(&mut self) -> Option<&mut T>;
}
impl Box<dyn Error> {
    pub fn downcast<T: Error + 'static>(self) -> Result<Box<T>, Box<dyn Error>>;
}
