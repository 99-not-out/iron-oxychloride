// std::fmt: what can be shown, and how.

use crate::error;
use crate::hash::Hash;
use crate::result;

#[diagnostic::on_unimplemented(message = "`{Self}` doesn't implement `std::fmt::Display`")]
pub trait Display { fn fmt(&self, f: &mut Formatter<'_>) -> Result; }
#[diagnostic::on_unimplemented(message = "`{Self}` doesn't implement `Debug`")]
pub trait Debug { fn fmt(&self, f: &mut Formatter<'_>) -> Result; }
// `{:x}`, `{:X}`, `{:b}`, `{:o}`, `{:e}` and `{:E}`
pub trait LowerHex { fn fmt(&self, f: &mut Formatter<'_>) -> Result; }
pub trait UpperHex { fn fmt(&self, f: &mut Formatter<'_>) -> Result; }
pub trait Binary { fn fmt(&self, f: &mut Formatter<'_>) -> Result; }
pub trait Octal { fn fmt(&self, f: &mut Formatter<'_>) -> Result; }
pub trait LowerExp { fn fmt(&self, f: &mut Formatter<'_>) -> Result; }
pub trait UpperExp { fn fmt(&self, f: &mut Formatter<'_>) -> Result; }
// `{:p}`: where what a pointer is to is
pub trait Pointer { fn fmt(&self, f: &mut Formatter<'_>) -> Result; }
// What `write!` writes to that is text. (The compiler knows it by this name:
// std::io has a `Write` too.)
#[known_as = "fmt::Write"]
pub trait Write {
    #[lisp = "fmt-write-str"]
    fn write_str(&mut self, text: &str) -> Result;
    #[provided] #[lisp = "fmt-write-char"]
    fn write_char(&mut self, c: char) -> Result;
    #[provided] #[lisp = "fmt-write-arguments"]
    fn write_fmt(&mut self, args: Arguments<'_>) -> Result;
}

#[lisp = "formatter"]
pub struct Formatter<'a>;
#[lisp = "fmt-error"]
pub struct Error;
pub const Error: Error;
// what `format_args!` gives: here it is the text by then
#[lisp = "fmt-arguments"]
pub struct Arguments<'a>;
impl<'a> Arguments<'a> {
    // (where there was nothing to work out, the text that it is)
    #[lisp = "arguments-as-text"]
    pub fn as_str(&self) -> Option<&'static str>;
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Alignment { Left, Right, Center }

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
    pub fn align(&self) -> Option<Alignment> {
        match side_asked_for(self) {
            '<' => Some(Alignment::Left),
            '>' => Some(Alignment::Right),
            '^' => Some(Alignment::Center),
            _ => None,
        }
    }
    pub fn sign_minus(&self) -> bool;
    pub fn sign_aware_zero_pad(&self) -> bool;
    #[lisp = "fmt-pad-integral"]
    pub fn pad_integral(&mut self, is_nonnegative: bool, prefix: &str, digits: &str) -> Result;
    #[lisp = "fmt-write-str"]
    pub fn write_fmt(&mut self, args: Arguments<'_>) -> Result;
    // a `{:?}` that is put together by hand
    pub fn debug_struct<'b>(&'b mut self, name: &str) -> DebugStruct<'b, 'a>;
    pub fn debug_tuple<'b>(&'b mut self, name: &str) -> DebugTuple<'b, 'a>;
    pub fn debug_list<'b>(&'b mut self) -> DebugList<'b, 'a>;
    pub fn debug_set<'b>(&'b mut self) -> DebugSet<'b, 'a>;
    pub fn debug_map<'b>(&'b mut self) -> DebugMap<'b, 'a>;
}
#[lisp = "debug-struct"]
pub struct DebugStruct<'a, 'b>;
#[lisp = "debug-tuple"]
pub struct DebugTuple<'a, 'b>;
#[lisp = "debug-list"]
pub struct DebugList<'a, 'b>;
#[lisp = "debug-set"]
pub struct DebugSet<'a, 'b>;
#[lisp = "debug-map"]
pub struct DebugMap<'a, 'b>;
impl<'a, 'b: 'a> DebugStruct<'a, 'b> {
    pub fn field(&mut self, name: &str, value: &dyn Debug) -> &mut Self;
    #[lisp = "debug-finish"]
    pub fn finish(&mut self) -> Result;
    pub fn finish_non_exhaustive(&mut self) -> Result;
}
impl<'a, 'b: 'a> DebugTuple<'a, 'b> {
    pub fn field(&mut self, value: &dyn Debug) -> &mut Self;
    #[lisp = "debug-finish"]
    pub fn finish(&mut self) -> Result;
    pub fn finish_non_exhaustive(&mut self) -> Result;
}
impl<'a, 'b: 'a> DebugList<'a, 'b> {
    pub fn entry(&mut self, entry: &dyn Debug) -> &mut Self;
    pub fn entries<D: Debug, I: IntoIterator<Item = D>>(&mut self, entries: I) -> &mut Self;
    #[lisp = "debug-finish"]
    pub fn finish(&mut self) -> Result;
    pub fn finish_non_exhaustive(&mut self) -> Result;
}
impl<'a, 'b: 'a> DebugSet<'a, 'b> {
    pub fn entry(&mut self, entry: &dyn Debug) -> &mut Self;
    pub fn entries<D: Debug, I: IntoIterator<Item = D>>(&mut self, entries: I) -> &mut Self;
    #[lisp = "debug-finish"]
    pub fn finish(&mut self) -> Result;
    pub fn finish_non_exhaustive(&mut self) -> Result;
}
impl<'a, 'b: 'a> DebugMap<'a, 'b> {
    pub fn key(&mut self, key: &dyn Debug) -> &mut Self;
    pub fn value(&mut self, value: &dyn Debug) -> &mut Self;
    pub fn entry(&mut self, key: &dyn Debug, value: &dyn Debug) -> &mut Self;
    pub fn entries<K: Debug, V: Debug, I: IntoIterator<Item = (K, V)>>(&mut self, entries: I)
        -> &mut Self;
    #[lisp = "debug-finish"]
    pub fn finish(&mut self) -> Result;
    pub fn finish_non_exhaustive(&mut self) -> Result;
}
fn side_asked_for(f: &Formatter<'_>) -> char;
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

// ---- numbers in other bases, and by their powers of ten

implement!(LowerHex, UpperHex, Binary, Octal, LowerExp, UpperExp
           for i8, i16, i32, i64, i128, isize, u8, u16, u32, u64, u128, usize);
implement!(LowerExp, UpperExp for f32, f64);
macro_rules! through_references {
    ($($trait:ident),*) => {
        $(impl<T: ?Sized + $trait> $trait for &T {}
          impl<T: ?Sized + $trait> $trait for &mut T {})*
    };
}
through_references!(LowerHex, UpperHex, Binary, Octal, LowerExp, UpperExp);
impl<T: ?Sized> Pointer for &T {}
impl<T: ?Sized> Pointer for &mut T {}
impl<T: ?Sized> Pointer for Box<T> {}
impl<T: ?Sized> Pointer for crate::rc::Rc<T> {}
impl<T: ?Sized> Pointer for crate::sync::Arc<T> {}
functions!(Pointer);

// ---- what is written to

#[alloc] impl Write for String {}
impl Write for Formatter<'_> {}
impl<W: ?Sized + Write> Write for &mut W {}

implement!(Display, Debug, Clone, Copy for Arguments<'_>);

#[alloc] #[lisp = "to-string"]
pub fn format(args: Arguments<'_>) -> String;
#[lisp = "fmt-write-str"]
pub fn write(output: &mut dyn Write, args: Arguments<'_>) -> Result;

// What a closure writes, as something that can be printed.
pub struct FromFn<F>(F);
pub fn from_fn<F: Fn(&mut Formatter<'_>) -> Result>(f: F) -> FromFn<F> { FromFn(f) }
impl<F: Fn(&mut Formatter<'_>) -> Result> Display for FromFn<F> {
    fn fmt(&self, f: &mut Formatter<'_>) -> Result { (self.0)(f) }
}
impl<F: Fn(&mut Formatter<'_>) -> Result> Debug for FromFn<F> {
    fn fmt(&self, f: &mut Formatter<'_>) -> Result { (self.0)(f) }
}

unsupported! {
    type NumBuffer;
}
