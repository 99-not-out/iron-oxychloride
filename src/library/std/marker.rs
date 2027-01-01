// std::marker

pub trait Copy: Clone {}
// (These four say nothing that a garbage-collected Rust needs to know: the
// compiler reads them and keeps nothing.)
#[lisp]
pub unsafe trait Send {}
#[lisp]
pub unsafe trait Sync {}
#[lisp]
pub trait Sized {}
#[lisp]
pub trait Unpin {}

// (It is all of these whatever T is, which is the one thing about it that
// no derive says.)
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Default)]
pub struct PhantomData<T>;

implement!(Copy for i8, i16, i32, i64, i128, isize, u8, u16, u32, u64, u128, usize, bool, char,
           f32, f64, ());
impl<T: ?Sized> Copy for &T {}
impl<T: Copy, const N: usize> Copy for [T; N] {}
tuples!(Copy);
long_tuples!(Copy);
functions!(Copy);

// (Nothing here moves what something points to, so there is nothing that it
// keeps anyone from.)
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Default)]
pub struct PhantomPinned;
