// std::error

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
