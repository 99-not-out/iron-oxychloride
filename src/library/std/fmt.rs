// std::fmt: what can be shown, and how.

use crate::error;
use crate::hash::Hash;
use crate::result;

#[diagnostic::on_unimplemented(message = "`{Self}` doesn't implement `std::fmt::Display`")]
pub trait Display { #[unsupported] fn fmt(&self, f: &mut Formatter) -> Result; }
#[diagnostic::on_unimplemented(message = "`{Self}` doesn't implement `Debug`")]
pub trait Debug { #[unsupported] fn fmt(&self, f: &mut Formatter) -> Result; }
// What `write!` writes to that is text. (The compiler knows it by itself:
// nothing asks the table about it.)
#[lisp]
pub trait Write {}

#[lisp = "formatter"]
pub struct Formatter<'a>;
#[lisp = "fmt-error"]
pub struct Error;

impl<'a> Formatter<'a> {
    #[lisp = "fmt-write-str"]
    pub fn write_str(&mut self, text: &str) -> Result;
    #[lisp = "fmt-pad"]
    pub fn pad(&mut self, text: &str) -> Result;
    // what stands after the `:` in `{:+#.2}`
    pub fn alternate(&self) -> bool;
    pub fn sign_plus(&self) -> bool;
    pub fn width(&self) -> Option<usize>;
    pub fn precision(&self) -> Option<usize>;
    pub fn fill(&self) -> char;
}
pub type Result = result::Result<(), Error>;

implement!(Display, Debug, Clone, Copy, Default, PartialEq, Eq, PartialOrd, Ord, Hash for Error);
impl error::Error for Error {}

// ---- numbers, bool, char, the unit, text

implement!(Display, Debug
           for i8, i16, i32, i64, i128, isize, u8, u16, u32, u64, u128, usize, bool, char,
               f32, f64, str);
implement!(Debug for ());

// ---- references, slices and arrays, tuples and functions

impl<T: ?Sized + Display> Display for &T {}
impl<T: ?Sized + Display> Display for &mut T {}
impl<T: ?Sized + Debug> Debug for &T {}
impl<T: ?Sized + Debug> Debug for &mut T {}
impl<T: Debug> Debug for [T] {}
impl<T: Debug, const N: usize> Debug for [T; N] {}
tuples!(Debug);
functions!(Debug);

unsupported! {
    trait Binary, LowerExp, LowerHex, Octal, Pointer, UpperExp, UpperHex;
    type Alignment, Arguments, DebugList, DebugMap, DebugSet, DebugStruct, DebugTuple, FromFn,
         NumBuffer;
    fn from_fn, write;
}
#[alloc] #[unsupported] pub fn format();
