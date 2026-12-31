// std::default

pub trait Default { fn default() -> Self; }

implement!(Default for i8, i16, i32, i64, i128, isize, u8, u16, u32, u64, u128, usize, bool, char,
           f32, f64, ());
impl Default for &str {}
impl<T> Default for &[T] {}
impl<T> Default for &mut [T] {}
impl<T> Default for *const T {}
impl<T> Default for *mut T {}

// (an array has a Default up to 32 long, and an empty one whatever it is of)
macro_rules! array_default {
    ($($n:literal),+) => { $(impl<T: Default> Default for [T; $n] {})+ };
}
impl<T> Default for [T; 0] {}
array_default!(1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16,
               17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32);

tuples!(Default);
