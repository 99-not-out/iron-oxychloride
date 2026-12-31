// std::iter: what is gone through, and what is made of that.

use crate::cmp::Ordering;
use crate::ops::{ControlFlow, Deref};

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
    fn map<B, F: FnMut(Self::Item) -> B>(self, each: F) -> impl Iterator<Item = B>
    where
        Self: Sized;
    #[provided] #[lisp = "iter-filter"]
    fn filter<P: FnMut(&Self::Item) -> bool>(self, keep: P) -> impl Iterator<Item = Self::Item>
    where
        Self: Sized;
    #[provided] #[lisp = "iter-filter-map"]
    fn filter_map<B, F: FnMut(Self::Item) -> Option<B>>(self, each: F) -> impl Iterator<Item = B>
    where
        Self: Sized;
    #[provided]
    fn flat_map<U: IntoIterator, F: FnMut(Self::Item) -> U>(self, each: F) -> impl Iterator<Item = U::Item>
    where
        Self: Sized;
    #[provided]
    fn flatten(self) -> impl Iterator<Item = <Self::Item as IntoIterator>::Item>
    where
        Self::Item: IntoIterator,
        Self: Sized;
    #[provided] #[lisp = "iter-inspect"]
    fn inspect<F: FnMut(&Self::Item)>(self, look: F) -> impl Iterator<Item = Self::Item>
    where
        Self: Sized;
    #[provided] #[lisp = "iter-enumerate"]
    fn enumerate(self) -> impl Iterator<Item = (usize, Self::Item)>
    where
        Self: Sized;
    #[provided] #[lisp = "iter-rev"]
    fn rev(self) -> impl Iterator<Item = Self::Item>
    where
        Self: DoubleEndedIterator,
        Self: Sized;
    #[provided] #[lisp = "iter-zip"]
    fn zip<U: IntoIterator>(self, other: U) -> impl Iterator<Item = (Self::Item, U::Item)>
    where
        Self: Sized;
    #[provided] #[lisp = "iter-chain"]
    fn chain<U: IntoIterator<Item = Self::Item>>(self, other: U) -> impl Iterator<Item = Self::Item>
    where
        Self: Sized;
    #[provided] #[lisp = "iter-take"]
    fn take(self, count: usize) -> impl Iterator<Item = Self::Item>
    where
        Self: Sized;
    #[provided] #[lisp = "iter-skip"]
    fn skip(self, count: usize) -> impl Iterator<Item = Self::Item>
    where
        Self: Sized;
    #[provided] #[lisp = "iter-step-by"]
    fn step_by(self, step: usize) -> impl Iterator<Item = Self::Item>
    where
        Self: Sized;
    #[provided] #[lisp = "iter-take-while"]
    fn take_while<P: FnMut(&Self::Item) -> bool>(self, holds: P) -> impl Iterator<Item = Self::Item>
    where
        Self: Sized;
    #[provided] #[lisp = "iter-skip-while"]
    fn skip_while<P: FnMut(&Self::Item) -> bool>(self, holds: P) -> impl Iterator<Item = Self::Item>
    where
        Self: Sized;
    #[provided] #[lisp = "iter-map-while"]
    fn map_while<B, P: FnMut(Self::Item) -> Option<B>>(self, each: P) -> impl Iterator<Item = B>
    where
        Self: Sized;
    #[provided]
    fn scan<S, B, F: FnMut(&mut S, Self::Item) -> Option<B>>(self, state: S, each: F) -> impl Iterator<Item = B>
    where
        Self: Sized;
    #[provided] #[lisp = "iter-peekable"]
    fn peekable(self) -> impl Iterator<Item = Self::Item>
    where
        Self: Sized;
    #[provided]
    fn fuse(self) -> impl Iterator<Item = Self::Item>
    where
        Self: Sized;
    #[provided] #[lisp = "iter-cycle"]
    fn cycle(self) -> impl Iterator<Item = Self::Item>
    where
        Self: Clone,
        Self: Sized;
    #[provided]
    fn cloned<'a, T: Clone + 'a>(self) -> impl Iterator<Item = T>
    where
        Self: Iterator<Item = &'a T>,
        Self: Sized;
    #[provided]
    fn copied<'a, T: Copy + 'a>(self) -> impl Iterator<Item = T>
    where
        Self: Iterator<Item = &'a T>,
        Self: Sized;
    #[provided]
    fn by_ref(&mut self) -> impl Iterator<Item = Self::Item> + '_
    where
        Self: Sized;

    // ---- what is made of all that it gives
    #[provided]
    fn collect<B: FromIterator<Self::Item>>(self) -> B
    where
        Self: Sized;
    #[provided]
    fn partition<B: Default + Extend<Self::Item>, F: FnMut(&Self::Item) -> bool>(self, goes_first: F) -> (B, B)
    where
        Self: Sized;
    #[provided]
    fn unzip<A, B, FromA: Default + Extend<A>, FromB: Default + Extend<B>>(self) -> (FromA, FromB)
    where
        Self: Iterator<Item = (A, B)>,
        Self: Sized;
    #[provided]
    fn sum<S: Sum<Self::Item>>(self) -> S
    where
        Self: Sized;
    #[provided]
    fn product<P: Product<Self::Item>>(self) -> P
    where
        Self: Sized;
    #[provided] #[lisp = "iter-fold"]
    fn fold<B, F: FnMut(B, Self::Item) -> B>(self, start: B, each: F) -> B
    where
        Self: Sized;
    #[provided] #[lisp = "iter-reduce"]
    fn reduce<F: FnMut(Self::Item, Self::Item) -> Self::Item>(self, each: F) -> Option<Self::Item>
    where
        Self: Sized;
    #[provided] #[lisp = "iter-for-each"]
    fn for_each<F: FnMut(Self::Item)>(self, each: F)
    where
        Self: Sized;
    #[provided] #[lisp = "iter-count"]
    fn count(self) -> usize
    where
        Self: Sized;

    // ---- one of the things that it gives, or where one is
    #[provided] #[lisp = "iter-last"]
    fn last(self) -> Option<Self::Item>
    where
        Self: Sized;
    #[provided] #[lisp = "iter-nth"]
    fn nth(&mut self, index: usize) -> Option<Self::Item>;
    #[provided] #[lisp = "iter-find"]
    fn find<P: FnMut(&Self::Item) -> bool>(&mut self, is_it: P) -> Option<Self::Item>
    where
        Self: Sized;
    #[provided] #[lisp = "iter-find-map"]
    fn find_map<B, F: FnMut(Self::Item) -> Option<B>>(&mut self, each: F) -> Option<B>
    where
        Self: Sized;
    #[provided] #[lisp = "iter-position"]
    fn position<P: FnMut(Self::Item) -> bool>(&mut self, is_it: P) -> Option<usize>
    where
        Self: Sized;
    #[provided] #[lisp = "iter-rposition"]
    fn rposition<P: FnMut(Self::Item) -> bool>(&mut self, is_it: P) -> Option<usize>
    where
        Self: ExactSizeIterator + DoubleEndedIterator,
        Self: Sized;
    #[provided] #[lisp = "iter-any"]
    fn any<F: FnMut(Self::Item) -> bool>(&mut self, holds: F) -> bool
    where
        Self: Sized;
    #[provided] #[lisp = "iter-all"]
    fn all<F: FnMut(Self::Item) -> bool>(&mut self, holds: F) -> bool
    where
        Self: Sized;
    #[provided]
    fn min(self) -> Option<Self::Item>
    where
        Self::Item: Ord,
        Self: Sized;
    #[provided]
    fn max(self) -> Option<Self::Item>
    where
        Self::Item: Ord,
        Self: Sized;
    #[provided] #[lisp = "iter-min-by"]
    fn min_by<F: FnMut(&Self::Item, &Self::Item) -> Ordering>(self, order: F) -> Option<Self::Item>
    where
        Self: Sized;
    #[provided] #[lisp = "iter-max-by"]
    fn max_by<F: FnMut(&Self::Item, &Self::Item) -> Ordering>(self, order: F) -> Option<Self::Item>
    where
        Self: Sized;
    #[provided]
    fn min_by_key<B: Ord, F: FnMut(&Self::Item) -> B>(self, key: F) -> Option<Self::Item>
    where
        Self: Sized;
    #[provided]
    fn max_by_key<B: Ord, F: FnMut(&Self::Item) -> B>(self, key: F) -> Option<Self::Item>
    where
        Self: Sized;

    // ---- beside another
    #[provided]
    fn eq<I: IntoIterator>(self, other: I) -> bool
    where
        Self::Item: PartialEq<I::Item>,
        Self: Sized;
    #[provided]
    fn ne<I: IntoIterator>(self, other: I) -> bool
    where
        Self::Item: PartialEq<I::Item>,
        Self: Sized;
    #[provided]
    fn cmp<I: IntoIterator<Item = Self::Item>>(self, other: I) -> Ordering
    where
        Self::Item: Ord,
        Self: Sized;
    #[provided]
    fn partial_cmp<I: IntoIterator>(self, other: I) -> Option<Ordering>
    where
        Self::Item: PartialOrd<I::Item>,
        Self: Sized;
    #[provided]
    fn lt<I: IntoIterator>(self, other: I) -> bool
    where
        Self::Item: PartialOrd<I::Item>,
        Self: Sized;
    #[provided]
    fn le<I: IntoIterator>(self, other: I) -> bool
    where
        Self::Item: PartialOrd<I::Item>,
        Self: Sized;
    #[provided]
    fn gt<I: IntoIterator>(self, other: I) -> bool
    where
        Self::Item: PartialOrd<I::Item>,
        Self: Sized;
    #[provided]
    fn ge<I: IntoIterator>(self, other: I) -> bool
    where
        Self::Item: PartialOrd<I::Item>,
        Self: Sized;

    // how many are left, at the least, and at the most if that is known
    #[provided] #[lisp = "iter-size-hint"]
    fn size_hint(&self) -> (usize, Option<usize>);

    // ---- as far as nothing goes wrong
    #[provided]
    fn try_fold<B, F: FnMut(B, Self::Item) -> R, R: Try<Output = B>>(&mut self, start: B, each: F) -> R
    where
        Self: Sized;
    #[provided]
    fn try_for_each<F: FnMut(Self::Item) -> R, R: Try<Output = ()>>(&mut self, each: F) -> R
    where
        Self: Sized;

    // ---- in order, each beside the one before it
    #[provided]
    fn is_sorted(self) -> bool
    where
        Self::Item: PartialOrd,
        Self: Sized,
    {
        self.is_sorted_by(|a, b| a <= b)
    }
    #[provided]
    fn is_sorted_by<F: FnMut(&Self::Item, &Self::Item) -> bool>(mut self, mut in_order: F) -> bool
    where
        Self: Sized,
    {
        let mut before = match self.next() {
            Some(first) => first,
            None => return true,
        };
        while let Some(item) = self.next() {
            if !in_order(&before, &item) {
                return false;
            }
            before = item;
        }
        true
    }
    #[provided]
    fn is_sorted_by_key<F: FnMut(Self::Item) -> K, K: PartialOrd>(self, key: F) -> bool
    where
        Self: Sized,
    {
        self.map(key).is_sorted()
    }
}

// What may stop short: an Option at a None, a Result at an Err, a ControlFlow
// at a Break. (Rust's own trait for it is not one that a program may name
// yet.) How each does is said in Lisp, in src/library/builtins.lisp.
trait Try { type Output; }
impl<T> Try for Option<T> { type Output = T; }
impl<T, E> Try for Result<T, E> { type Output = T; }
impl<B, C> Try for ControlFlow<B, C> { type Output = C; }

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
// (An iterator is of one type here, which says what it gives and not whether it
// can be gone through from its end or knows how long it is: every one is taken
// to be all three. One of the program's is each that it has an impl of.)
pub trait DoubleEndedIterator: Iterator {
    #[lisp = "iter-next-back-opt"]
    fn next_back(&mut self) -> Option<Self::Item>;
    #[provided] #[lisp = "iter-nth-back"]
    fn nth_back(&mut self, index: usize) -> Option<Self::Item>;
    #[provided] #[lisp = "iter-rfold"]
    fn rfold<B, F: FnMut(B, Self::Item) -> B>(self, start: B, each: F) -> B
    where
        Self: Sized;
    #[provided] #[lisp = "iter-rfind"]
    fn rfind<P: FnMut(&Self::Item) -> bool>(&mut self, is_it: P) -> Option<Self::Item>
    where
        Self: Sized;
    #[provided]
    fn try_rfold<B, F: FnMut(B, Self::Item) -> R, R: Try<Output = B>>(&mut self, start: B, each: F) -> R
    where
        Self: Sized;
}
pub trait FusedIterator: Iterator {}
pub trait ExactSizeIterator: Iterator {
    #[provided] #[lisp = "iter-exact-len"]
    fn len(&self) -> usize;
}

impl<I: Iterator> Peekable<I> {
    #[lisp = "iter-peek-opt"]
    pub fn peek(&mut self) -> Option<&I::Item>;

    // The next one, if it passes: else it is still the next.
    pub fn next_if<P: FnOnce(&I::Item) -> bool>(&mut self, passes: P) -> Option<I::Item> {
        let taken = match self.peek() {
            Some(next) => passes(next),
            None => false,
        };
        if taken { self.next() } else { None }
    }
    pub fn next_if_eq<T>(&mut self, wanted: &T) -> Option<I::Item>
    where
        T: ?Sized,
        I::Item: PartialEq<T>,
    {
        self.next_if(|next| next == wanted)
    }
    pub fn peek_mut(&mut self) -> Option<&mut I::Item>;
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
#[lisp = "endless"]
pub fn repeat_with<T, F: FnMut() -> T>(make: F) -> impl Iterator<Item = T>;
#[lisp = "iter-from-fn"]
pub fn from_fn<T, F: FnMut() -> Option<T>>(next: F) -> impl Iterator<Item = T>;
#[lisp = "iter-successors"]
pub fn successors<T, F: FnMut(&T) -> Option<T>>(first: Option<T>, next: F) -> impl Iterator<Item = T>;
#[lisp = "iter-chain"]
pub fn chain<A: IntoIterator, B: IntoIterator<Item = A::Item>>(a: A, b: B) -> impl Iterator<Item = A::Item>;
pub fn once_with<T, F: FnOnce() -> T>(make: F) -> impl Iterator<Item = T> {
    let mut make = Some(make);
    from_fn(move || make.take().map(|make| make()))
}
#[lisp = "iter-zip"]
pub fn zip<A: IntoIterator, B: IntoIterator>(a: A, b: B) -> impl Iterator<Item = (A::Item, B::Item)>;

#[lisp = "iter"]
pub struct Map<I, F>;
#[lisp = "iter"]
pub struct FilterMap<I, F>;
#[lisp = "iter"]
pub struct MapWhile<I, F>;
#[lisp = "iter"]
pub struct Scan<I, S, F>;
#[lisp = "iter"]
pub struct FromFn<F>;
#[lisp = "iter"]
pub struct RepeatWith<F>;
#[lisp = "iter"]
pub struct OnceWith<F>;
iterators! {
    Filter<I, P> of <I as Iterator>::Item;
    Inspect<I, F> of <I as Iterator>::Item;
    SkipWhile<I, P> of <I as Iterator>::Item;
    TakeWhile<I, P> of <I as Iterator>::Item;
    Fuse<I> of <I as Iterator>::Item;
    Cloned<I> of <<I as Iterator>::Item as Deref>::Target;
    Copied<I> of <<I as Iterator>::Item as Deref>::Target;
    FlatMap<I, U, F> of <U as IntoIterator>::Item;
    Flatten<I> of <<I as Iterator>::Item as IntoIterator>::Item;
    Empty<T> of T;
    Once<T> of T;
    Repeat<T> of T;
    RepeatN<T> of T;
    Successors<T, F> of T;
}

unsupported! {
}
