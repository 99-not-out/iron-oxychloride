// std::borrow: what lends what, and what owns what a reference lends.

pub trait Borrow<Borrowed> { fn borrow(&self) -> &Borrowed; }
pub trait BorrowMut<Borrowed>: Borrow<Borrowed> { fn borrow_mut(&mut self) -> &mut Borrowed; }
#[alloc]
pub trait ToOwned {
    type Owned;
    fn to_owned(&self) -> Self::Owned;
    #[provided] #[unsupported]
    fn clone_into(&self, target: &mut Self::Owned);
}

impl<T: ?Sized> Borrow<T> for T {}
impl<T: ?Sized> Borrow<T> for &T {}
impl<T: ?Sized> Borrow<T> for &mut T {}
impl<T, const N: usize> Borrow<[T]> for [T; N] {}

impl<T: ?Sized> BorrowMut<T> for T {}
impl<T: ?Sized> BorrowMut<T> for &mut T {}
impl<T, const N: usize> BorrowMut<[T]> for [T; N] {}

impl ToOwned for str { type Owned = String; }
impl<T: Clone> ToOwned for [T] { type Owned = Vec<T>; }
impl<T: Clone> ToOwned for T { type Owned = T; }

#[alloc] #[unsupported] pub struct Cow;
