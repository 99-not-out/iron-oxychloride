// std::clone

pub trait Clone {
    fn clone(&self) -> Self;
    #[provided]
    fn clone_from(&mut self, source: &Self);
}

implement!(Clone for i8, i16, i32, i64, i128, isize, u8, u16, u32, u64, u128, usize, bool, char,
           f32, f64, ());
impl<T: ?Sized> Clone for &T {}
impl<T: Clone, const N: usize> Clone for [T; N] {}
tuples!(Clone);
long_tuples!(Clone);
functions!(Clone);
