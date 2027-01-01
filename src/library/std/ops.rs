// std::ops: the operators, indexing, what is behind a reference, and the
// ranges.

use crate::slice::SliceIndex;

#[diagnostic::on_unimplemented(
    Self = "{integer}",
    Rhs = "{float}",
    message = "cannot add a float to an integer"
)]
#[diagnostic::on_unimplemented(
    Self = "{float}",
    Rhs = "{integer}",
    message = "cannot add an integer to a float"
)]
#[diagnostic::on_unimplemented(
    message = "cannot add `{Rhs}` to `{Self}`",
    label = "no implementation for `{Self} + {Rhs}`"
)]
pub trait Add<Rhs = Self> { type Output; fn add(self, rhs: Rhs) -> Self::Output; }
#[diagnostic::on_unimplemented(
    message = "cannot subtract `{Rhs}` from `{Self}`",
    label = "no implementation for `{Self} - {Rhs}`"
)]
pub trait Sub<Rhs = Self> { type Output; fn sub(self, rhs: Rhs) -> Self::Output; }
#[diagnostic::on_unimplemented(
    message = "cannot multiply `{Self}` by `{Rhs}`",
    label = "no implementation for `{Self} * {Rhs}`"
)]
pub trait Mul<Rhs = Self> { type Output; fn mul(self, rhs: Rhs) -> Self::Output; }
#[diagnostic::on_unimplemented(
    message = "cannot divide `{Self}` by `{Rhs}`",
    label = "no implementation for `{Self} / {Rhs}`"
)]
pub trait Div<Rhs = Self> { type Output; fn div(self, rhs: Rhs) -> Self::Output; }
#[diagnostic::on_unimplemented(
    message = "cannot calculate the remainder of `{Self}` divided by `{Rhs}`",
    label = "no implementation for `{Self} % {Rhs}`"
)]
pub trait Rem<Rhs = Self> { type Output; fn rem(self, rhs: Rhs) -> Self::Output; }
#[diagnostic::on_unimplemented(
    message = "no implementation for `{Self} & {Rhs}`",
    label = "no implementation for `{Self} & {Rhs}`"
)]
pub trait BitAnd<Rhs = Self> { type Output; fn bitand(self, rhs: Rhs) -> Self::Output; }
#[diagnostic::on_unimplemented(
    message = "no implementation for `{Self} | {Rhs}`",
    label = "no implementation for `{Self} | {Rhs}`"
)]
pub trait BitOr<Rhs = Self> { type Output; fn bitor(self, rhs: Rhs) -> Self::Output; }
#[diagnostic::on_unimplemented(
    message = "no implementation for `{Self} ^ {Rhs}`",
    label = "no implementation for `{Self} ^ {Rhs}`"
)]
pub trait BitXor<Rhs = Self> { type Output; fn bitxor(self, rhs: Rhs) -> Self::Output; }
#[diagnostic::on_unimplemented(
    message = "no implementation for `{Self} << {Rhs}`",
    label = "no implementation for `{Self} << {Rhs}`"
)]
pub trait Shl<Rhs = Self> { type Output; fn shl(self, rhs: Rhs) -> Self::Output; }
#[diagnostic::on_unimplemented(
    message = "no implementation for `{Self} >> {Rhs}`",
    label = "no implementation for `{Self} >> {Rhs}`"
)]
pub trait Shr<Rhs = Self> { type Output; fn shr(self, rhs: Rhs) -> Self::Output; }
pub trait Neg { type Output; fn neg(self) -> Self::Output; }
pub trait Not { type Output; fn not(self) -> Self::Output; }

#[diagnostic::on_unimplemented(
    message = "cannot add-assign `{Rhs}` to `{Self}`",
    label = "no implementation for `{Self} += {Rhs}`"
)]
pub trait AddAssign<Rhs = Self> { #[unsupported] fn add_assign(&mut self, rhs: Rhs); }
#[diagnostic::on_unimplemented(
    message = "cannot subtract-assign `{Rhs}` from `{Self}`",
    label = "no implementation for `{Self} -= {Rhs}`"
)]
pub trait SubAssign<Rhs = Self> { #[unsupported] fn sub_assign(&mut self, rhs: Rhs); }
#[diagnostic::on_unimplemented(
    message = "cannot multiply-assign `{Self}` by `{Rhs}`",
    label = "no implementation for `{Self} *= {Rhs}`"
)]
pub trait MulAssign<Rhs = Self> { #[unsupported] fn mul_assign(&mut self, rhs: Rhs); }
#[diagnostic::on_unimplemented(
    message = "cannot divide-assign `{Self}` by `{Rhs}`",
    label = "no implementation for `{Self} /= {Rhs}`"
)]
pub trait DivAssign<Rhs = Self> { #[unsupported] fn div_assign(&mut self, rhs: Rhs); }
#[diagnostic::on_unimplemented(
    message = "cannot calculate and assign the remainder of `{Self}` divided by `{Rhs}`",
    label = "no implementation for `{Self} %= {Rhs}`"
)]
pub trait RemAssign<Rhs = Self> { #[unsupported] fn rem_assign(&mut self, rhs: Rhs); }
#[diagnostic::on_unimplemented(
    message = "no implementation for `{Self} &= {Rhs}`",
    label = "no implementation for `{Self} &= {Rhs}`"
)]
pub trait BitAndAssign<Rhs = Self> { #[unsupported] fn bitand_assign(&mut self, rhs: Rhs); }
#[diagnostic::on_unimplemented(
    message = "no implementation for `{Self} |= {Rhs}`",
    label = "no implementation for `{Self} |= {Rhs}`"
)]
pub trait BitOrAssign<Rhs = Self> { #[unsupported] fn bitor_assign(&mut self, rhs: Rhs); }
#[diagnostic::on_unimplemented(
    message = "no implementation for `{Self} ^= {Rhs}`",
    label = "no implementation for `{Self} ^= {Rhs}`"
)]
pub trait BitXorAssign<Rhs = Self> { #[unsupported] fn bitxor_assign(&mut self, rhs: Rhs); }
#[diagnostic::on_unimplemented(
    message = "no implementation for `{Self} <<= {Rhs}`",
    label = "no implementation for `{Self} <<= {Rhs}`"
)]
pub trait ShlAssign<Rhs = Self> { #[unsupported] fn shl_assign(&mut self, rhs: Rhs); }
#[diagnostic::on_unimplemented(
    message = "no implementation for `{Self} >>= {Rhs}`",
    label = "no implementation for `{Self} >>= {Rhs}`"
)]
pub trait ShrAssign<Rhs = Self> { #[unsupported] fn shr_assign(&mut self, rhs: Rhs); }

#[diagnostic::on_unimplemented(
    message = "the type `{Self}` cannot be indexed by `{Idx}`",
    label = "`{Self}` cannot be indexed by `{Idx}`"
)]
pub trait Index<Idx> { type Output; #[unsupported] fn index(&self, index: Idx) -> &Self::Output; }
#[diagnostic::on_unimplemented(
    message = "the type `{Self}` cannot be mutably indexed by `{Idx}`",
    label = "`{Self}` cannot be mutably indexed by `{Idx}`"
)]
pub trait IndexMut<Idx>: Index<Idx> { #[unsupported] fn index_mut(&mut self, index: Idx) -> &mut Self::Output; }

pub trait Deref { type Target: ?Sized; fn deref(&self) -> &Self::Target; }
pub trait DerefMut: Deref { fn deref_mut(&mut self) -> &mut Self::Target; }
pub trait Drop { #[unsupported] fn drop(&mut self); }
// (What can be called: the compiler knows these three by itself.)
#[lisp]
pub trait FnOnce {}
#[lisp]
pub trait FnMut {}
#[lisp]
pub trait Fn {}

// ------------------------------------------------------------------
// The ranges, which are ordinary structs. (What is not ordinary about one
// is said in builtins-ranges.lisp.)

#[derive(Debug, Clone, PartialEq, Eq, Hash, Default)]
pub struct Range<T> {
    pub start: T,
    pub end: T,
}

#[derive(Debug, Clone, PartialEq, Eq, Hash)]
pub struct RangeInclusive<T> {
    start: T,
    end: T,
    exhausted: bool,
}

impl<T> Range<T> {
    pub fn contains<U: ?Sized + PartialOrd<T>>(&self, item: &U) -> bool
    where
        T: PartialOrd<U>;
}
impl<T: PartialOrd<T>> Range<T> {
    pub fn is_empty(&self) -> bool;
}
impl<T: PartialOrd<T>> RangeInclusive<T> {
    pub fn is_empty(&self) -> bool;
}
impl<T> RangeInclusive<T> {
    pub fn contains<U: ?Sized + PartialOrd<T>>(&self, item: &U) -> bool
    where
        T: PartialOrd<U>;
    pub fn new(start: T, end: T) -> RangeInclusive<T>;
    pub fn start(&self) -> &T;
    pub fn end(&self) -> &T;
    pub fn into_inner(self) -> (T, T);
}

// (one that is written without one of its ends, or without either)
#[derive(Debug, Clone, PartialEq, Eq, Hash)]
pub struct RangeFrom<T> {
    pub start: T,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub struct RangeTo<T> {
    pub end: T,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub struct RangeToInclusive<T> {
    pub end: T,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default)]
pub struct RangeFull;

macro_rules! has_in_it {
    ($($range:ident),+) => {$(
        impl<T> $range<T> {
            pub fn contains<U: ?Sized + PartialOrd<T>>(&self, item: &U) -> bool
            where
                T: PartialOrd<U>;
        }
    )+};
}
has_in_it!(RangeFrom, RangeTo, RangeToInclusive);

// Where a range starts, or ends.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum Bound<T> {
    Included(T),
    Excluded(T),
    Unbounded,
}

impl<T> Bound<T> {
    pub fn as_ref(&self) -> Bound<&T> {
        match self {
            Bound::Included(at) => Bound::Included(at),
            Bound::Excluded(at) => Bound::Excluded(at),
            Bound::Unbounded => Bound::Unbounded,
        }
    }
    pub fn map<U, F: FnOnce(T) -> U>(self, change: F) -> Bound<U> {
        match self {
            Bound::Included(at) => Bound::Included(change(at)),
            Bound::Excluded(at) => Bound::Excluded(change(at)),
            Bound::Unbounded => Bound::Unbounded,
        }
    }
}
impl<T: Clone> Bound<&T> {
    pub fn cloned(self) -> Bound<T> { self.map(|at| at.clone()) }
}

// Whatever has a start and an end of these kinds: each of the ranges, and a
// pair of bounds, which is the one way to leave out a start.
pub trait RangeBounds<T: ?Sized> {
    fn start_bound(&self) -> Bound<&T>;
    fn end_bound(&self) -> Bound<&T>;
    #[provided]
    fn contains<U: ?Sized + PartialOrd<T>>(&self, item: &U) -> bool
    where
        T: PartialOrd<U>;
}

macro_rules! bounded {
    ($($range:ident),+) => {$(
        impl<T> RangeBounds<T> for $range<T> {}
        impl<T> RangeBounds<T> for $range<&T> {}
    )+};
}
bounded!(Range, RangeInclusive, RangeFrom, RangeTo, RangeToInclusive);
impl<T: ?Sized> RangeBounds<T> for RangeFull {}
impl<T> RangeBounds<T> for (Bound<T>, Bound<T>) {}
impl<'a, T: ?Sized + 'a> RangeBounds<T> for (Bound<&'a T>, Bound<&'a T>) {}

// ------------------------------------------------------------------
// Whether to go on

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum ControlFlow<B, C = ()> {
    Continue(C),
    Break(B),
}

impl<B, C> ControlFlow<B, C> {
    pub fn is_break(&self) -> bool { matches!(self, ControlFlow::Break(_)) }
    pub fn is_continue(&self) -> bool { matches!(self, ControlFlow::Continue(_)) }
    pub fn break_value(self) -> Option<B> {
        match self {
            ControlFlow::Break(stopped) => Some(stopped),
            ControlFlow::Continue(_) => None,
        }
    }
    pub fn continue_value(self) -> Option<C> {
        match self {
            ControlFlow::Break(_) => None,
            ControlFlow::Continue(so_far) => Some(so_far),
        }
    }
    pub fn map_break<T, F: FnOnce(B) -> T>(self, change: F) -> ControlFlow<T, C> {
        match self {
            ControlFlow::Break(stopped) => ControlFlow::Break(change(stopped)),
            ControlFlow::Continue(so_far) => ControlFlow::Continue(so_far),
        }
    }
    pub fn map_continue<T, F: FnOnce(C) -> T>(self, change: F) -> ControlFlow<B, T> {
        match self {
            ControlFlow::Break(stopped) => ControlFlow::Break(stopped),
            ControlFlow::Continue(so_far) => ControlFlow::Continue(change(so_far)),
        }
    }
}

// ------------------------------------------------------------------
// What is behind what: `*x`, and where a method is looked for next

impl<T: ?Sized> Deref for &T { type Target = T; }
impl<T: ?Sized> Deref for &mut T { type Target = T; }
impl<T: ?Sized> DerefMut for &mut T {}

// ------------------------------------------------------------------
// What is indexed by what: a row by a place gives the element there, and by
// a range of places the part of the row that those are. Text is indexed by
// ranges only.

impl<T, I: SliceIndex<[T]>> Index<I> for [T] { type Output = I::Output; }
impl<T, I: SliceIndex<[T]>> IndexMut<I> for [T] {}
impl<T, I: SliceIndex<[T]>, const N: usize> Index<I> for [T; N] { type Output = I::Output; }
impl<T, I: SliceIndex<[T]>, const N: usize> IndexMut<I> for [T; N] {}
impl<I: SliceIndex<str>> Index<I> for str { type Output = I::Output; }
impl<I: SliceIndex<str>> IndexMut<I> for str {}

// ------------------------------------------------------------------
// The operators of the numbers
//
// A number has each operator with itself, and so has a `&` of one: that is
// four impls, as the library writes them, and not one that is generic. The
// reason is what rustc says where none fits: it names the bound that the one
// impl written for a type asks, and there is none to name here.

// TRAITS for TYPES: each operator of each type with itself, in the four ways
// that the two may be behind a `&`.
macro_rules! operators {
    ($first:ident, $($rest:ident),+ for $($ty:ty),+) => {
        operators!($first for $($ty),+);
        operators!($($rest),+ for $($ty),+);
    };
    ($trait:ident for $($ty:ty),+) => {$(
        impl $trait for $ty { type Output = $ty; }
        impl $trait<&$ty> for $ty { type Output = $ty; }
        impl $trait<$ty> for &$ty { type Output = $ty; }
        impl $trait<&$ty> for &$ty { type Output = $ty; }
    )+};
}

// TRAITS for TYPES: each operator that takes one value, of each type and of
// a `&` of it.
macro_rules! unary {
    ($first:ident, $($rest:ident),+ for $($ty:ty),+) => {
        unary!($first for $($ty),+);
        unary!($($rest),+ for $($ty),+);
    };
    ($trait:ident for $($ty:ty),+) => {$(
        impl $trait for $ty { type Output = $ty; }
        impl $trait for &$ty { type Output = $ty; }
    )+};
}

// TRAITS for TYPES: each operator that assigns, of each type with itself and
// with a `&` of itself.
macro_rules! assigning {
    ($first:ident, $($rest:ident),+ for $($ty:ty),+) => {
        assigning!($first for $($ty),+);
        assigning!($($rest),+ for $($ty),+);
    };
    ($trait:ident for $($ty:ty),+) => {$(
        impl $trait for $ty {}
        impl $trait<&$ty> for $ty {}
    )+};
}

operators!(Add, Sub, Mul, Div, Rem
           for i8, i16, i32, i64, i128, isize, u8, u16, u32, u64, u128, usize, f32, f64);
operators!(BitAnd, BitOr, BitXor
           for i8, i16, i32, i64, i128, isize, u8, u16, u32, u64, u128, usize, bool);
unary!(Neg for i8, i16, i32, i64, i128, isize, f32, f64);
unary!(Not for i8, i16, i32, i64, i128, isize, u8, u16, u32, u64, u128, usize, bool);
assigning!(AddAssign, SubAssign, MulAssign, DivAssign, RemAssign
           for i8, i16, i32, i64, i128, isize, u8, u16, u32, u64, u128, usize, f32, f64);
assigning!(BitAndAssign, BitOrAssign, BitXorAssign
           for i8, i16, i32, i64, i128, isize, u8, u16, u32, u64, u128, usize, bool);

// An integer is shifted by an integer of any type: TYPE; the TYPES it is
// shifted by.
macro_rules! shifted {
    ($ty:ty; $($by:ty),+) => {$(
        impl Shl<$by> for $ty { type Output = $ty; }
        impl Shl<&$by> for $ty { type Output = $ty; }
        impl Shl<$by> for &$ty { type Output = $ty; }
        impl Shl<&$by> for &$ty { type Output = $ty; }
        impl Shr<$by> for $ty { type Output = $ty; }
        impl Shr<&$by> for $ty { type Output = $ty; }
        impl Shr<$by> for &$ty { type Output = $ty; }
        impl Shr<&$by> for &$ty { type Output = $ty; }
        impl ShlAssign<$by> for $ty {}
        impl ShlAssign<&$by> for $ty {}
        impl ShrAssign<$by> for $ty {}
        impl ShrAssign<&$by> for $ty {}
    )+};
}

macro_rules! shifts {
    ($($ty:ty),+) => {
        $(shifted!($ty; i8, i16, i32, i64, i128, isize, u8, u16, u32, u64, u128, usize);)+
    };
}

shifts!(i8, i16, i32, i64, i128, isize, u8, u16, u32, u64, u128, usize);

// (that which an `async` closure is: the parser reads a bound on one as the
// `Fn` of its kind)
unsupported! { trait AsyncFn, AsyncFnMut, AsyncFnOnce; }
