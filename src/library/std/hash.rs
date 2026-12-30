// std::hash

use crate::fmt::Debug;

pub trait Hash {
    fn hash<H: Hasher>(&self, state: &mut H);
    // (known by its name)
    #[provided] #[unsupported]
    fn hash_slice<H: Hasher>(data: &[Self], state: &mut H);
}
// A hasher is fed bytes, and `finish` gives a number for all that it was
// fed. `DefaultHasher` is the one there is, and what each of these does with
// it is said in src/library/builtins-hash.lisp.
pub trait Hasher {
    #[lisp = "hasher-finish"]
    fn finish(&self) -> u64;
    #[lisp = "hasher-write-bytes"]
    fn write(&mut self, bytes: &[u8]);
    fn write_u8(&mut self, n: u8);
    fn write_u16(&mut self, n: u16);
    fn write_u32(&mut self, n: u32);
    fn write_u64(&mut self, n: u64);
    fn write_u128(&mut self, n: u128);
    fn write_usize(&mut self, n: usize);
    fn write_i8(&mut self, n: i8);
    fn write_i16(&mut self, n: i16);
    fn write_i32(&mut self, n: i32);
    fn write_i64(&mut self, n: i64);
    fn write_i128(&mut self, n: i128);
    fn write_isize(&mut self, n: isize);
}

#[std]
#[lisp = "default-hasher"]
pub struct DefaultHasher;

impl DefaultHasher {
    #[lisp = "make-default-hasher"]
    pub fn new() -> DefaultHasher;
}
impl Hasher for DefaultHasher {}
implement!(Debug, Clone, Default for DefaultHasher);
// (this is, at run time, the hasher that it refers to)
impl<H: ?Sized + Hasher> Hasher for &mut H {}

implement!(Hash for i8, i16, i32, i64, i128, isize, u8, u16, u32, u64, u128, usize, bool, char,
           (), str);
impl<T: ?Sized + Hash> Hash for &T {}
impl<T: ?Sized + Hash> Hash for &mut T {}
impl<T: Hash> Hash for [T] {}
impl<T: Hash, const N: usize> Hash for [T; N] {}
tuples!(Hash);
functions!(Hash);

unsupported! { trait BuildHasher; type BuildHasherDefault, SipHasher; }
#[std] #[unsupported] pub struct RandomState;
