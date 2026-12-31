// std::hash

use crate::fmt::Debug;

pub trait Hash {
    fn hash<H: Hasher>(&self, state: &mut H);
    #[provided]
    fn hash_slice<H: Hasher>(data: &[Self], state: &mut H);
}
// A hasher is fed bytes, and `finish` gives a number for all that it was
// fed. `DefaultHasher` is the library's, and a program may have others. What
// each of these does where a hasher has none of its own is said in
// src/library/builtins-hash.lisp.
pub trait Hasher {
    #[lisp = "hasher-finish"]
    fn finish(&self) -> u64;
    #[lisp = "hasher-write-bytes"]
    fn write(&mut self, bytes: &[u8]);
    #[provided]
    fn write_u8(&mut self, n: u8);
    #[provided]
    fn write_u16(&mut self, n: u16);
    #[provided]
    fn write_u32(&mut self, n: u32);
    #[provided]
    fn write_u64(&mut self, n: u64);
    #[provided]
    fn write_u128(&mut self, n: u128);
    #[provided]
    fn write_usize(&mut self, n: usize);
    #[provided]
    fn write_i8(&mut self, n: i8);
    #[provided]
    fn write_i16(&mut self, n: i16);
    #[provided]
    fn write_i32(&mut self, n: i32);
    #[provided]
    fn write_i64(&mut self, n: i64);
    #[provided]
    fn write_i128(&mut self, n: i128);
    #[provided]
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

// What a map or a set hashes its keys with is built anew for each key.
pub trait BuildHasher {
    type Hasher: Hasher;
    fn build_hasher(&self) -> Self::Hasher;
    #[provided]
    fn hash_one<T: Hash>(&self, x: T) -> u64 where Self: Sized;
}

// the one that builds a `DefaultHasher`,
#[std]
#[lisp = "random-state"]
pub struct RandomState;

impl RandomState {
    pub fn new() -> RandomState {
        RandomState::default()
    }
}
impl BuildHasher for RandomState { type Hasher = DefaultHasher; }
implement!(Debug, Clone, Default for RandomState);

// and the one that builds the default of any other
#[lisp = "build-hasher-default"]
pub struct BuildHasherDefault<H>;

impl<H> BuildHasherDefault<H> {
    pub fn new() -> BuildHasherDefault<H> {
        BuildHasherDefault::default()
    }
}
impl<H: Default + Hasher> BuildHasher for BuildHasherDefault<H> { type Hasher = H; }
whatever!(Debug, Clone, Default, PartialEq, Eq whatever BuildHasherDefault);

implement!(Hash for i8, i16, i32, i64, i128, isize, u8, u16, u32, u64, u128, usize, bool, char,
           (), str);
impl<T: ?Sized + Hash> Hash for &T {}
impl<T: ?Sized + Hash> Hash for &mut T {}
impl<T: Hash> Hash for [T] {}
impl<T: Hash, const N: usize> Hash for [T; N] {}
tuples!(Hash);
functions!(Hash);

unsupported! { type SipHasher; }
