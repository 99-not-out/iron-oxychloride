// std::iter: what is gone through, and what is made of that.

use crate::cmp::Ordering;

#[diagnostic::on_unimplemented(
    message = "`{Self}` is not an iterator",
    label = "`{Self}` is not an iterator"
)]
pub trait Iterator {
    type Item;
    #[lisp = "iter-next-opt"]
    fn next(&mut self) -> Option<Self::Item>;

    // ---- another iterator, made of this one
    #[provided] #[lisp = "iter-map"]
    fn map<B, F: FnMut(Self::Item) -> B>(self, each: F) -> impl Iterator<Item = B>;
    #[provided] #[lisp = "iter-filter"]
    fn filter<P: FnMut(&Self::Item) -> bool>(self, keep: P) -> impl Iterator<Item = Self::Item>;
    #[provided] #[lisp = "iter-filter-map"]
    fn filter_map<B, F: FnMut(Self::Item) -> Option<B>>(self, each: F) -> impl Iterator<Item = B>;
    #[provided]
    fn flat_map<U: IntoIterator, F: FnMut(Self::Item) -> U>(self, each: F) -> impl Iterator<Item = U::Item>;
    #[provided]
    fn flatten(self) -> impl Iterator<Item = <Self::Item as IntoIterator>::Item>
    where
        Self::Item: IntoIterator;
    #[provided] #[lisp = "iter-inspect"]
    fn inspect<F: FnMut(&Self::Item)>(self, look: F) -> impl Iterator<Item = Self::Item>;
    #[provided] #[lisp = "iter-enumerate"]
    fn enumerate(self) -> impl Iterator<Item = (usize, Self::Item)>;
    #[provided] #[lisp = "iter-rev"]
    fn rev(self) -> impl Iterator<Item = Self::Item>
    where
        Self: DoubleEndedIterator;
    #[provided] #[lisp = "iter-zip"]
    fn zip<U: IntoIterator>(self, other: U) -> impl Iterator<Item = (Self::Item, U::Item)>;
    #[provided] #[lisp = "iter-chain"]
    fn chain<U: IntoIterator<Item = Self::Item>>(self, other: U) -> impl Iterator<Item = Self::Item>;
    #[provided] #[lisp = "iter-take"]
    fn take(self, count: usize) -> impl Iterator<Item = Self::Item>;
    #[provided] #[lisp = "iter-skip"]
    fn skip(self, count: usize) -> impl Iterator<Item = Self::Item>;
    #[provided] #[lisp = "iter-step-by"]
    fn step_by(self, step: usize) -> impl Iterator<Item = Self::Item>;
    #[provided] #[lisp = "iter-take-while"]
    fn take_while<P: FnMut(&Self::Item) -> bool>(self, holds: P) -> impl Iterator<Item = Self::Item>;
    #[provided] #[lisp = "iter-skip-while"]
    fn skip_while<P: FnMut(&Self::Item) -> bool>(self, holds: P) -> impl Iterator<Item = Self::Item>;
    #[provided] #[lisp = "iter-map-while"]
    fn map_while<B, P: FnMut(Self::Item) -> Option<B>>(self, each: P) -> impl Iterator<Item = B>;
    #[provided]
    fn scan<S, B, F: FnMut(&mut S, Self::Item) -> Option<B>>(self, state: S, each: F) -> impl Iterator<Item = B>;
    #[provided] #[lisp = "iter-peekable"]
    fn peekable(self) -> impl Iterator<Item = Self::Item>;
    #[provided]
    fn fuse(self) -> impl Iterator<Item = Self::Item>;
    #[provided] #[lisp = "iter-cycle"]
    fn cycle(self) -> impl Iterator<Item = Self::Item>
    where
        Self: Clone;
    #[provided]
    fn cloned<'a, T: Clone + 'a>(self) -> impl Iterator<Item = T>
    where
        Self: Iterator<Item = &'a T>;
    #[provided]
    fn copied<'a, T: Copy + 'a>(self) -> impl Iterator<Item = T>
    where
        Self: Iterator<Item = &'a T>;
    #[provided]
    fn by_ref(&mut self) -> impl Iterator<Item = Self::Item> + '_;

    // ---- what is made of all that it gives
    #[provided]
    fn collect<B: FromIterator<Self::Item>>(self) -> B;
    #[provided]
    fn partition<B: Default + Extend<Self::Item>, F: FnMut(&Self::Item) -> bool>(self, goes_first: F) -> (B, B);
    #[provided]
    fn unzip<A, B, FromA: Default + Extend<A>, FromB: Default + Extend<B>>(self) -> (FromA, FromB)
    where
        Self: Iterator<Item = (A, B)>;
    #[provided]
    fn sum<S: Sum<Self::Item>>(self) -> S;
    #[provided]
    fn product<P: Product<Self::Item>>(self) -> P;
    #[provided] #[lisp = "iter-fold"]
    fn fold<B, F: FnMut(B, Self::Item) -> B>(self, start: B, each: F) -> B;
    #[provided] #[lisp = "iter-reduce"]
    fn reduce<F: FnMut(Self::Item, Self::Item) -> Self::Item>(self, each: F) -> Option<Self::Item>;
    #[provided] #[lisp = "iter-for-each"]
    fn for_each<F: FnMut(Self::Item)>(self, each: F);
    #[provided] #[lisp = "iter-count"]
    fn count(self) -> usize;

    // ---- one of the things that it gives, or where one is
    #[provided] #[lisp = "iter-last"]
    fn last(self) -> Option<Self::Item>;
    #[provided] #[lisp = "iter-nth"]
    fn nth(&mut self, index: usize) -> Option<Self::Item>;
    #[provided] #[lisp = "iter-find"]
    fn find<P: FnMut(&Self::Item) -> bool>(&mut self, is_it: P) -> Option<Self::Item>;
    #[provided] #[lisp = "iter-find-map"]
    fn find_map<B, F: FnMut(Self::Item) -> Option<B>>(&mut self, each: F) -> Option<B>;
    #[provided] #[lisp = "iter-position"]
    fn position<P: FnMut(Self::Item) -> bool>(&mut self, is_it: P) -> Option<usize>;
    #[provided] #[lisp = "iter-rposition"]
    fn rposition<P: FnMut(Self::Item) -> bool>(&mut self, is_it: P) -> Option<usize>
    where
        Self: ExactSizeIterator + DoubleEndedIterator;
    #[provided] #[lisp = "iter-any"]
    fn any<F: FnMut(Self::Item) -> bool>(&mut self, holds: F) -> bool;
    #[provided] #[lisp = "iter-all"]
    fn all<F: FnMut(Self::Item) -> bool>(&mut self, holds: F) -> bool;
    #[provided]
    fn min(self) -> Option<Self::Item>
    where
        Self::Item: Ord;
    #[provided]
    fn max(self) -> Option<Self::Item>
    where
        Self::Item: Ord;
    #[provided] #[lisp = "iter-min-by"]
    fn min_by<F: FnMut(&Self::Item, &Self::Item) -> Ordering>(self, order: F) -> Option<Self::Item>;
    #[provided] #[lisp = "iter-max-by"]
    fn max_by<F: FnMut(&Self::Item, &Self::Item) -> Ordering>(self, order: F) -> Option<Self::Item>;
    #[provided]
    fn min_by_key<B: Ord, F: FnMut(&Self::Item) -> B>(self, key: F) -> Option<Self::Item>;
    #[provided]
    fn max_by_key<B: Ord, F: FnMut(&Self::Item) -> B>(self, key: F) -> Option<Self::Item>;

    // ---- beside another
    #[provided]
    fn eq<I: IntoIterator>(self, other: I) -> bool
    where
        Self::Item: PartialEq<I::Item>;
    #[provided]
    fn ne<I: IntoIterator>(self, other: I) -> bool
    where
        Self::Item: PartialEq<I::Item>;
    #[provided]
    fn cmp<I: IntoIterator<Item = Self::Item>>(self, other: I) -> Ordering
    where
        Self::Item: Ord;
    #[provided]
    fn partial_cmp<I: IntoIterator>(self, other: I) -> Option<Ordering>
    where
        Self::Item: PartialOrd<I::Item>;
    #[provided]
    fn lt<I: IntoIterator>(self, other: I) -> bool
    where
        Self::Item: PartialOrd<I::Item>;
    #[provided]
    fn le<I: IntoIterator>(self, other: I) -> bool
    where
        Self::Item: PartialOrd<I::Item>;
    #[provided]
    fn gt<I: IntoIterator>(self, other: I) -> bool
    where
        Self::Item: PartialOrd<I::Item>;
    #[provided]
    fn ge<I: IntoIterator>(self, other: I) -> bool
    where
        Self::Item: PartialOrd<I::Item>;

    // (known by their names)
    #[provided] #[unsupported]
    fn size_hint(&self) -> (usize, Option<usize>);
    #[provided] #[unsupported]
    fn try_fold<B, F, R>(&mut self, start: B, each: F) -> R;
    #[provided] #[unsupported]
    fn try_for_each<F, R>(&mut self, each: F) -> R;
    #[provided] #[unsupported]
    fn is_sorted(self) -> bool;
    #[provided] #[unsupported]
    fn is_sorted_by<F>(self, in_order: F) -> bool;
    #[provided] #[unsupported]
    fn is_sorted_by_key<F, K>(self, key: F) -> bool;
}
#[diagnostic::on_unimplemented(
    message = "`{Self}` is not an iterator",
    label = "`{Self}` is not an iterator"
)]
pub trait IntoIterator { type Item; type IntoIter; fn into_iter(self) -> Self::IntoIter; }
#[diagnostic::on_unimplemented(
    message = "a value of type `{Self}` cannot be built from an iterator over elements of type `{A}`",
    label = "value of type `{Self}` cannot be built from `std::iter::Iterator<Item={A}>`"
)]
pub trait FromIterator<A> { fn from_iter<I: IntoIterator<Item = A>>(iter: I) -> Self; }
pub trait Extend<A> { fn extend<I: IntoIterator<Item = A>>(&mut self, iter: I); }
#[diagnostic::on_unimplemented(
    message = "a value of type `{Self}` cannot be made by summing an iterator over elements of type `{A}`",
    label = "value of type `{Self}` cannot be made by summing a `std::iter::Iterator<Item={A}>`"
)]
pub trait Sum<A = Self> { #[unsupported] fn sum<I: Iterator<Item = A>>(iter: I) -> Self; }
#[diagnostic::on_unimplemented(
    message = "a value of type `{Self}` cannot be made by multiplying all elements of type `{A}` from an iterator",
    label = "value of type `{Self}` cannot be made by multiplying all elements from a `std::iter::Iterator<Item={A}>`"
)]
pub trait Product<A = Self> { #[unsupported] fn product<I: Iterator<Item = A>>(iter: I) -> Self; }
// (Every iterator here can be gone through from its end, and knows how
// long it is: the compiler knows these two by itself.)
#[lisp]
pub trait DoubleEndedIterator: Iterator {
    #[lisp = "iter-next-back-opt"]
    fn next_back(&mut self) -> Option<Self::Item>;
    #[provided] #[lisp = "iter-nth-back"]
    fn nth_back(&mut self, index: usize) -> Option<Self::Item>;
    #[provided] #[lisp = "iter-rfold"]
    fn rfold<B, F: FnMut(B, Self::Item) -> B>(self, start: B, each: F) -> B;
    #[provided] #[lisp = "iter-rfind"]
    fn rfind<P: FnMut(&Self::Item) -> bool>(&mut self, is_it: P) -> Option<Self::Item>;
    // (known by its name)
    #[provided] #[unsupported]
    fn try_rfold<B, F, R>(&mut self, start: B, each: F) -> R;
}
#[lisp]
pub trait ExactSizeIterator: Iterator {
    #[provided] #[lisp = "iter-exact-len"]
    fn len(&self) -> usize;
}

impl<I: Iterator> Peekable<I> {
    #[lisp = "iter-peek-opt"]
    pub fn peek(&mut self) -> Option<&I::Item>;
}

// The iterators by their own names: each is an iterator, as every one is
// here, of what its name says.
#[lisp = "iter"]
pub struct Chain<A, B>;
#[lisp = "iter"]
pub struct Cycle<I>;
#[lisp = "iter"]
pub struct Enumerate<I>;
#[lisp = "iter"]
pub struct Peekable<I>;
#[lisp = "iter"]
pub struct Rev<I>;
#[lisp = "iter"]
pub struct Skip<I>;
#[lisp = "iter"]
pub struct StepBy<I>;
#[lisp = "iter"]
pub struct Take<I>;
#[lisp = "iter"]
pub struct Zip<A, B>;

// ---- sums and products of numbers, and of references to them

macro_rules! summed {
    ($($number:ty),+) => {$(
        impl Sum for $number {}
        impl Sum<&$number> for $number {}
        impl Product for $number {}
        impl Product<&$number> for $number {}
    )+};
}
summed!(i8, i16, i32, i64, i128, isize, u8, u16, u32, u64, u128, usize, f32, f64);

// ---- nothing at all, of nothings; and two collections at once, of pairs

impl Extend<()> for () {}
impl FromIterator<()> for () {}
impl<A: Extend<T>, B: Extend<U>, T, U> Extend<(T, U)> for (A, B) {}
impl<A: Default + Extend<T>, B: Default + Extend<U>, T, U> FromIterator<(T, U)> for (A, B) {}

// (Each of these makes a struct of its own in Rust, `Empty<T>`, `Once<T>`:
// here what goes through something is one type.)
pub fn empty<T>() -> impl Iterator<Item = T>;
pub fn once<T>(value: T) -> impl Iterator<Item = T>;
pub fn repeat<T: Clone>(value: T) -> impl Iterator<Item = T>;
pub fn repeat_n<T: Clone>(value: T, count: usize) -> impl Iterator<Item = T>;
#[lisp = "forward-only"]
pub fn repeat_with<T, F: FnMut() -> T>(make: F) -> impl Iterator<Item = T>;
#[lisp = "iter-from-fn"]
pub fn from_fn<T, F: FnMut() -> Option<T>>(next: F) -> impl Iterator<Item = T>;
#[lisp = "iter-successors"]
pub fn successors<T, F: FnMut(&T) -> Option<T>>(first: Option<T>, next: F) -> impl Iterator<Item = T>;
#[lisp = "iter-zip"]
pub fn zip<A: IntoIterator, B: IntoIterator>(a: A, b: B) -> impl Iterator<Item = (A::Item, B::Item)>;

unsupported! {
    trait FusedIterator;
    type Cloned, Copied, Empty, Filter, FilterMap, FlatMap, Flatten, FromFn, Fuse, Inspect, Map,
         MapWhile, Once, OnceWith, Repeat, RepeatN, RepeatWith, Scan, SkipWhile, Successors,
         TakeWhile;
    fn chain, once_with;
}
