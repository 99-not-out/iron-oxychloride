// What the standard library has that is declared in Rust itself. The
// compiler reads this file when it is built, with the parser that reads a
// program, and what is declared here is in the crate `std` from then on.
//
// It is not a program: nothing here has a body that is compiled. A method
// is declared so that the compiler knows its signature, and what a call of
// it becomes is said in src/library/builtins*.lisp. But for a method that a
// trait provides, `ne` beside `eq`: its body is what each impl that a
// program writes has for it, as it would be of a trait of the program's.

// ------------------------------------------------------------------
// The traits that a program may implement, declared the way the standard
// library declares them.

#[diagnostic::on_unimplemented(message = "`{Self}` doesn't implement `std::fmt::Display`")]
trait Display { fn fmt(&self, f: &mut Formatter) -> fmt::Result; }
#[diagnostic::on_unimplemented(message = "`{Self}` doesn't implement `Debug`")]
trait Debug { fn fmt(&self, f: &mut Formatter) -> fmt::Result; }
trait Clone { fn clone(&self) -> Self; }
trait Copy: Clone {}
trait Default { fn default() -> Self; }
#[diagnostic::on_unimplemented(
    message = "can't compare `{Self}` with `{Rhs}`",
    label = "no implementation for `{Self} == {Rhs}`"
)]
trait PartialEq<Rhs = Self> {
    fn eq(&self, other: &Rhs) -> bool;
    fn ne(&self, other: &Rhs) -> bool { !self.eq(other) }
}
trait Eq: PartialEq {}
#[diagnostic::on_unimplemented(
    message = "can't compare `{Self}` with `{Rhs}`",
    label = "no implementation for `{Self} < {Rhs}` and `{Self} > {Rhs}`"
)]
trait PartialOrd<Rhs = Self>: PartialEq<Rhs> {
    fn partial_cmp(&self, other: &Rhs) -> Option<Ordering>;
    fn lt(&self, other: &Rhs) -> bool { self.partial_cmp(other) == Some(Ordering::Less) }
    fn le(&self, other: &Rhs) -> bool {
        match self.partial_cmp(other) {
            Some(Ordering::Less) | Some(Ordering::Equal) => true,
            _ => false,
        }
    }
    fn gt(&self, other: &Rhs) -> bool { self.partial_cmp(other) == Some(Ordering::Greater) }
    fn ge(&self, other: &Rhs) -> bool {
        match self.partial_cmp(other) {
            Some(Ordering::Greater) | Some(Ordering::Equal) => true,
            _ => false,
        }
    }
}
trait Ord: Eq + PartialOrd { fn cmp(&self, other: &Self) -> Ordering; }
trait Hash { fn hash<H: Hasher>(&self, state: &mut H); }
// A hasher is fed bytes, and `finish` gives a number for all that it was
// fed. `DefaultHasher` is the one there is, and what each of these does with
// it is said in src/library/builtins-hash.lisp.
trait Hasher {
    fn finish(&self) -> u64;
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
trait Error: std::fmt::Debug + std::fmt::Display {
    fn source(&self) -> Option<&dyn std::error::Error> { None }
}
trait Drop { fn drop(&mut self); }
trait Read { fn read(&mut self, buf: &mut [u8]) -> io::Result<usize>; }
trait BufRead: std::io::Read {}
trait Write {
    fn write(&mut self, buf: &[u8]) -> io::Result<usize>;
    fn flush(&mut self) -> io::Result<()>;
}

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
trait Add<Rhs = Self> { type Output; fn add(self, rhs: Rhs) -> Self::Output; }
#[diagnostic::on_unimplemented(
    message = "cannot subtract `{Rhs}` from `{Self}`",
    label = "no implementation for `{Self} - {Rhs}`"
)]
trait Sub<Rhs = Self> { type Output; fn sub(self, rhs: Rhs) -> Self::Output; }
#[diagnostic::on_unimplemented(
    message = "cannot multiply `{Self}` by `{Rhs}`",
    label = "no implementation for `{Self} * {Rhs}`"
)]
trait Mul<Rhs = Self> { type Output; fn mul(self, rhs: Rhs) -> Self::Output; }
#[diagnostic::on_unimplemented(
    message = "cannot divide `{Self}` by `{Rhs}`",
    label = "no implementation for `{Self} / {Rhs}`"
)]
trait Div<Rhs = Self> { type Output; fn div(self, rhs: Rhs) -> Self::Output; }
#[diagnostic::on_unimplemented(
    message = "cannot calculate the remainder of `{Self}` divided by `{Rhs}`",
    label = "no implementation for `{Self} % {Rhs}`"
)]
trait Rem<Rhs = Self> { type Output; fn rem(self, rhs: Rhs) -> Self::Output; }
#[diagnostic::on_unimplemented(
    message = "no implementation for `{Self} & {Rhs}`",
    label = "no implementation for `{Self} & {Rhs}`"
)]
trait BitAnd<Rhs = Self> { type Output; fn bitand(self, rhs: Rhs) -> Self::Output; }
#[diagnostic::on_unimplemented(
    message = "no implementation for `{Self} | {Rhs}`",
    label = "no implementation for `{Self} | {Rhs}`"
)]
trait BitOr<Rhs = Self> { type Output; fn bitor(self, rhs: Rhs) -> Self::Output; }
#[diagnostic::on_unimplemented(
    message = "no implementation for `{Self} ^ {Rhs}`",
    label = "no implementation for `{Self} ^ {Rhs}`"
)]
trait BitXor<Rhs = Self> { type Output; fn bitxor(self, rhs: Rhs) -> Self::Output; }
#[diagnostic::on_unimplemented(
    message = "no implementation for `{Self} << {Rhs}`",
    label = "no implementation for `{Self} << {Rhs}`"
)]
trait Shl<Rhs = Self> { type Output; fn shl(self, rhs: Rhs) -> Self::Output; }
#[diagnostic::on_unimplemented(
    message = "no implementation for `{Self} >> {Rhs}`",
    label = "no implementation for `{Self} >> {Rhs}`"
)]
trait Shr<Rhs = Self> { type Output; fn shr(self, rhs: Rhs) -> Self::Output; }
trait Neg { type Output; fn neg(self) -> Self::Output; }
trait Not { type Output; fn not(self) -> Self::Output; }

#[diagnostic::on_unimplemented(
    message = "cannot add-assign `{Rhs}` to `{Self}`",
    label = "no implementation for `{Self} += {Rhs}`"
)]
trait AddAssign<Rhs = Self> { fn add_assign(&mut self, rhs: Rhs); }
#[diagnostic::on_unimplemented(
    message = "cannot subtract-assign `{Rhs}` from `{Self}`",
    label = "no implementation for `{Self} -= {Rhs}`"
)]
trait SubAssign<Rhs = Self> { fn sub_assign(&mut self, rhs: Rhs); }
#[diagnostic::on_unimplemented(
    message = "cannot multiply-assign `{Self}` by `{Rhs}`",
    label = "no implementation for `{Self} *= {Rhs}`"
)]
trait MulAssign<Rhs = Self> { fn mul_assign(&mut self, rhs: Rhs); }
#[diagnostic::on_unimplemented(
    message = "cannot divide-assign `{Self}` by `{Rhs}`",
    label = "no implementation for `{Self} /= {Rhs}`"
)]
trait DivAssign<Rhs = Self> { fn div_assign(&mut self, rhs: Rhs); }
#[diagnostic::on_unimplemented(
    message = "cannot calculate and assign the remainder of `{Self}` divided by `{Rhs}`",
    label = "no implementation for `{Self} %= {Rhs}`"
)]
trait RemAssign<Rhs = Self> { fn rem_assign(&mut self, rhs: Rhs); }
#[diagnostic::on_unimplemented(
    message = "no implementation for `{Self} &= {Rhs}`",
    label = "no implementation for `{Self} &= {Rhs}`"
)]
trait BitAndAssign<Rhs = Self> { fn bitand_assign(&mut self, rhs: Rhs); }
#[diagnostic::on_unimplemented(
    message = "no implementation for `{Self} |= {Rhs}`",
    label = "no implementation for `{Self} |= {Rhs}`"
)]
trait BitOrAssign<Rhs = Self> { fn bitor_assign(&mut self, rhs: Rhs); }
#[diagnostic::on_unimplemented(
    message = "no implementation for `{Self} ^= {Rhs}`",
    label = "no implementation for `{Self} ^= {Rhs}`"
)]
trait BitXorAssign<Rhs = Self> { fn bitxor_assign(&mut self, rhs: Rhs); }
#[diagnostic::on_unimplemented(
    message = "no implementation for `{Self} <<= {Rhs}`",
    label = "no implementation for `{Self} <<= {Rhs}`"
)]
trait ShlAssign<Rhs = Self> { fn shl_assign(&mut self, rhs: Rhs); }
#[diagnostic::on_unimplemented(
    message = "no implementation for `{Self} >>= {Rhs}`",
    label = "no implementation for `{Self} >>= {Rhs}`"
)]
trait ShrAssign<Rhs = Self> { fn shr_assign(&mut self, rhs: Rhs); }

#[diagnostic::on_unimplemented(
    message = "the type `{Self}` cannot be indexed by `{Idx}`",
    label = "`{Self}` cannot be indexed by `{Idx}`"
)]
trait Index<Idx> { type Output; fn index(&self, index: Idx) -> &Self::Output; }
#[diagnostic::on_unimplemented(
    message = "the type `{Self}` cannot be mutably indexed by `{Idx}`",
    label = "`{Self}` cannot be mutably indexed by `{Idx}`"
)]
trait IndexMut<Idx>: std::ops::Index<Idx> { fn index_mut(&mut self, index: Idx) -> &mut Self::Output; }
// What a row or text is indexed by, T being what is indexed: a `[u8]`, a
// `str`. Its Output is what indexing by it gives.
#[diagnostic::on_unimplemented(
    T = "str",
    Self = "{integer}",
    message = "the type `{T}` cannot be indexed by `{Self}`",
    label = "string indices are ranges of `usize`",
    note = "you can use `.chars().nth()` or `.bytes().nth()`"
)]
#[diagnostic::on_unimplemented(
    T = "str",
    message = "the type `{T}` cannot be indexed by `{Self}`",
    label = "string indices are ranges of `usize`"
)]
#[diagnostic::on_unimplemented(
    message = "the type `{T}` cannot be indexed by `{Self}`",
    label = "slice indices are of type `usize` or ranges of `usize`"
)]
trait SliceIndex<T: ?Sized> { type Output: ?Sized; }

trait From<T> { fn from(value: T) -> Self; }
trait Into<T> { fn into(self) -> T; }
trait TryFrom<T> { type Error; fn try_from(value: T) -> Result<Self, Self::Error>; }
trait TryInto<T> { type Error; fn try_into(self) -> Result<T, Self::Error>; }
trait FromStr { type Err; fn from_str(s: &str) -> Result<Self, Self::Err>; }
trait AsRef<T: ?Sized> { fn as_ref(&self) -> &T; }
trait AsMut<T: ?Sized> { fn as_mut(&mut self) -> &mut T; }
#[diagnostic::on_unimplemented(
    message = "`{Self}` is not an iterator",
    label = "`{Self}` is not an iterator"
)]
trait Iterator { type Item; fn next(&mut self) -> Option<Self::Item>; }
#[diagnostic::on_unimplemented(
    message = "a value of type `{Self}` cannot be built from an iterator over elements of type `{A}`",
    label = "value of type `{Self}` cannot be built from `std::iter::Iterator<Item={A}>`"
)]
trait FromIterator<A> { fn from_iter<I: IntoIterator<Item = A>>(iter: I) -> Self; }
trait Extend<A> { fn extend<I: IntoIterator<Item = A>>(&mut self, iter: I); }
#[diagnostic::on_unimplemented(
    message = "a value of type `{Self}` cannot be made by summing an iterator over elements of type `{A}`",
    label = "value of type `{Self}` cannot be made by summing a `std::iter::Iterator<Item={A}>`"
)]
trait Sum<A = Self> { fn sum<I: Iterator<Item = A>>(iter: I) -> Self; }
#[diagnostic::on_unimplemented(
    message = "a value of type `{Self}` cannot be made by multiplying all elements of type `{A}` from an iterator",
    label = "value of type `{Self}` cannot be made by multiplying all elements from a `std::iter::Iterator<Item={A}>`"
)]
trait Product<A = Self> { fn product<I: Iterator<Item = A>>(iter: I) -> Self; }
trait ToOwned { type Owned; fn to_owned(&self) -> Self::Owned; }
trait ToString { fn to_string(&self) -> String; }
trait Borrow<Borrowed> { fn borrow(&self) -> &Borrowed; }
trait BorrowMut<Borrowed>: Borrow<Borrowed> { fn borrow_mut(&mut self) -> &mut Borrowed; }
trait Deref { type Target: ?Sized; fn deref(&self) -> &Self::Target; }
trait DerefMut: Deref { fn deref_mut(&mut self) -> &mut Self::Target; }
trait Any {}
trait IntoIterator { type Item; type IntoIter; fn into_iter(self) -> Self::IntoIter; }

// ------------------------------------------------------------------
// The generic types that are ordinary structs. (What is not ordinary about
// `Reverse<T>` is its order: see REVERSED-ORDER-FORM. And about a range,
// see builtins-ranges.lisp.)

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Default)]
struct PhantomData<T>;

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Default)]
struct Reverse<T>(pub T);

#[derive(Debug, Clone, PartialEq, Eq, Hash, Default)]
struct Range<T> {
    pub start: T,
    pub end: T,
}

#[derive(Debug, Clone, PartialEq, Eq, Hash)]
struct RangeInclusive<T> {
    start: T,
    end: T,
    exhausted: bool,
}

// (A range that is written without one of its ends is never a value here:
// it is gone through, or it says which part of a row is meant. These are
// the types that `row[2..]` and `text[..=4]` ask the table about.)
#[derive(Debug, Clone, PartialEq, Eq, Hash)]
struct RangeFrom<T> {
    pub start: T,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
struct RangeTo<T> {
    pub end: T,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
struct RangeToInclusive<T> {
    pub end: T,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default)]
struct RangeFull;

// ------------------------------------------------------------------
// Which of the library's types implement which of its traits
// (docs/adr/0021). An impl here has no functions: what the trait's methods
// do for the type is built in. tests/impls.py asks rustc about each pair of
// a type and a trait, and tests/impls.lisp holds what is here to its
// answers.
//
// A `#[derive]` above writes its impls as it does in a program: of
// `Reverse<T>`, `Range<T>` and `RangeInclusive<T>`. (And of `PhantomData<T>`
// with nothing asked of T, which is the one thing about it that no derive
// says.)

// TRAITS for TYPES: each of the traits, for each of the types.
macro_rules! implement {
    ($($trait:ident),+ for $first:ty, $($rest:ty),+) => {
        implement!($($trait),+ for $first);
        implement!($($trait),+ for $($rest),+);
    };
    ($($trait:ident),+ for $ty:ty) => { $(impl $trait for $ty {})+ };
}

// TRAITS of NAME<T>: each trait for NAME<T>, where T has it.
macro_rules! lifted {
    ($($trait:ident),+ of $name:ident) => { $(impl<T: $trait> $trait for $name<T> {})+ };
}

// TRAITS whatever NAME<T>: each trait for NAME<T>, with nothing asked of T.
macro_rules! whatever {
    ($($trait:ident),+ whatever $name:ident) => { $(impl<T> $trait for $name<T> {})+ };
}

// ---- numbers, bool, char, the unit

implement!(Display, Debug, Clone, Copy, Default, PartialEq, Eq, PartialOrd, Ord, Hash
           for i8, i16, i32, i64, i128, isize, u8, u16, u32, u64, u128, usize, bool, char);
implement!(Display, Debug, Clone, Copy, Default, PartialEq, PartialOrd for f32, f64);
implement!(Debug, Clone, Copy, Default, PartialEq, Eq, PartialOrd, Ord, Hash for ());

// ---- text

implement!(Display, Debug, PartialEq, Eq, PartialOrd, Ord, Hash for str);
implement!(Display, Debug, Clone, Default, PartialEq, Eq, PartialOrd, Ord, Hash for String);
impl Default for &str {}
impl Default for &OsStr {}
impl Default for Box<str> {}
impl Clone for Box<str> {}
impl Default for Rc<str> {}
impl Default for Arc<str> {}

// ---- references

impl<T: ?Sized> Clone for &T {}
impl<T: ?Sized> Copy for &T {}
impl<T: ?Sized + Display> Display for &T {}
impl<T: ?Sized + Display> Display for &mut T {}
impl<T: ?Sized + Debug> Debug for &T {}
impl<T: ?Sized + Debug> Debug for &mut T {}
impl<A: ?Sized + PartialEq<B>, B: ?Sized> PartialEq<&B> for &A {}
impl<A: ?Sized + PartialEq<B>, B: ?Sized> PartialEq<&mut B> for &mut A {}
impl<A: ?Sized + PartialEq<B>, B: ?Sized> PartialEq<&mut B> for &A {}
impl<A: ?Sized + PartialEq<B>, B: ?Sized> PartialEq<&B> for &mut A {}
impl<A: ?Sized + Eq> Eq for &A {}
impl<A: ?Sized + Eq> Eq for &mut A {}
impl<A: ?Sized + PartialOrd<B>, B: ?Sized> PartialOrd<&B> for &A {}
impl<A: ?Sized + PartialOrd<B>, B: ?Sized> PartialOrd<&mut B> for &mut A {}
impl<A: ?Sized + Ord> Ord for &A {}
impl<A: ?Sized + Ord> Ord for &mut A {}
impl<T: ?Sized + Hash> Hash for &T {}
impl<T: ?Sized + Hash> Hash for &mut T {}

// ---- slices and arrays

impl<T: Debug> Debug for [T] {}
impl<T: PartialEq<U>, U> PartialEq<[U]> for [T] {}
impl<T: Eq> Eq for [T] {}
impl<T: PartialOrd> PartialOrd for [T] {}
impl<T: Ord> Ord for [T] {}
impl<T: Hash> Hash for [T] {}
impl<T> Default for &[T] {}
impl<T> Default for &mut [T] {}
impl<T> Default for Box<[T]> {}
impl<T: Clone> Clone for Box<[T]> {}
impl<T> Default for Rc<[T]> {}
impl<T> Default for Arc<[T]> {}

impl<T: Debug, const N: usize> Debug for [T; N] {}
impl<T: Clone, const N: usize> Clone for [T; N] {}
impl<T: Copy, const N: usize> Copy for [T; N] {}
impl<T: PartialEq<U>, U, const N: usize> PartialEq<[U; N]> for [T; N] {}
impl<T: Eq, const N: usize> Eq for [T; N] {}
impl<T: PartialOrd, const N: usize> PartialOrd for [T; N] {}
impl<T: Ord, const N: usize> Ord for [T; N] {}
impl<T: Hash, const N: usize> Hash for [T; N] {}

// (an array has a Default up to 32 long, and an empty one whatever it is of)
macro_rules! array_default {
    ($($n:literal),+) => { $(impl<T: Default> Default for [T; $n] {})+ };
}
impl<T> Default for [T; 0] {}
array_default!(1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16,
               17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32);

// ---- tuples: up to twelve long, as the library has them. (One of any
// length is Clone and Copy where what is in it is: here, up to sixteen.)

macro_rules! tuple {
    ($trait:ident: $($name:ident),+) => { impl<$($name: $trait),+> $trait for ($($name,)+) {} };
}
macro_rules! tuples {
    ($($name:ident),+) => {
        tuple!(Debug: $($name),+);
        tuple!(Clone: $($name),+);
        tuple!(Copy: $($name),+);
        tuple!(Default: $($name),+);
        tuple!(PartialEq: $($name),+);
        tuple!(Eq: $($name),+);
        tuple!(PartialOrd: $($name),+);
        tuple!(Ord: $($name),+);
        tuple!(Hash: $($name),+);
    };
}
macro_rules! long_tuples {
    ($($name:ident),+) => {
        tuple!(Clone: $($name),+);
        tuple!(Copy: $($name),+);
    };
}
tuples!(A);
tuples!(A, B);
tuples!(A, B, C);
tuples!(A, B, C, D);
tuples!(A, B, C, D, E);
tuples!(A, B, C, D, E, F);
tuples!(A, B, C, D, E, F, G);
tuples!(A, B, C, D, E, F, G, H);
tuples!(A, B, C, D, E, F, G, H, I);
tuples!(A, B, C, D, E, F, G, H, I, J);
tuples!(A, B, C, D, E, F, G, H, I, J, K);
tuples!(A, B, C, D, E, F, G, H, I, J, K, L);
long_tuples!(A, B, C, D, E, F, G, H, I, J, K, L, M);
long_tuples!(A, B, C, D, E, F, G, H, I, J, K, L, M, N);
long_tuples!(A, B, C, D, E, F, G, H, I, J, K, L, M, N, O);
long_tuples!(A, B, C, D, E, F, G, H, I, J, K, L, M, N, O, P);

// ---- functions: `fn(A, B) -> R`, up to twelve parameters

macro_rules! function {
    ($($name:ident),*) => {
        impl<R, $($name),*> Debug for fn($($name),*) -> R {}
        impl<R, $($name),*> Clone for fn($($name),*) -> R {}
        impl<R, $($name),*> Copy for fn($($name),*) -> R {}
        impl<R, $($name),*> PartialEq for fn($($name),*) -> R {}
        impl<R, $($name),*> Eq for fn($($name),*) -> R {}
        impl<R, $($name),*> PartialOrd for fn($($name),*) -> R {}
        impl<R, $($name),*> Ord for fn($($name),*) -> R {}
        impl<R, $($name),*> Hash for fn($($name),*) -> R {}
    };
}
function!();
function!(A);
function!(A, B);
function!(A, B, C);
function!(A, B, C, D);
function!(A, B, C, D, E);
function!(A, B, C, D, E, F);
function!(A, B, C, D, E, F, G);
function!(A, B, C, D, E, F, G, H);
function!(A, B, C, D, E, F, G, H, I);
function!(A, B, C, D, E, F, G, H, I, J);
function!(A, B, C, D, E, F, G, H, I, J, K);
function!(A, B, C, D, E, F, G, H, I, J, K, L);

// ---- Option, Result, Ordering

lifted!(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash of Option);
impl<T> Default for Option<T> {}

macro_rules! of_both {
    ($($trait:ident),+ of $name:ident) => { $(impl<T: $trait, E: $trait> $trait for $name<T, E> {})+ };
}
of_both!(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash of Result);

implement!(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash for Ordering);

// ---- Vec and the other collections

impl<T: Debug> Debug for Vec<T> {}
impl<T: Clone> Clone for Vec<T> {}
impl<T> Default for Vec<T> {}
impl<T: PartialEq<U>, U> PartialEq<Vec<U>> for Vec<T> {}
impl<T: Eq> Eq for Vec<T> {}
impl<T: PartialOrd> PartialOrd for Vec<T> {}
impl<T: Ord> Ord for Vec<T> {}
impl<T: Hash> Hash for Vec<T> {}

lifted!(Debug, Clone, PartialEq, Eq, PartialOrd, Ord, Hash of VecDeque);
lifted!(Debug, Clone, PartialEq, Eq, PartialOrd, Ord, Hash of LinkedList);
lifted!(Debug, Clone, PartialEq, Eq, PartialOrd, Ord, Hash of BTreeSet);
whatever!(Default whatever VecDeque);
whatever!(Default whatever LinkedList);
whatever!(Default whatever BTreeSet);

of_both!(Debug, Clone, PartialEq, Eq, PartialOrd, Ord, Hash of BTreeMap);
impl<K, V> Default for BTreeMap<K, V> {}

impl<K: Debug, V: Debug> Debug for HashMap<K, V> {}
impl<K: Clone, V: Clone> Clone for HashMap<K, V> {}
impl<K, V> Default for HashMap<K, V> {}
impl<K: Eq + Hash, V: PartialEq> PartialEq for HashMap<K, V> {}
impl<K: Eq + Hash, V: Eq> Eq for HashMap<K, V> {}
impl<K: Debug, V: Debug> Debug for Entry<K, V> {}

impl<T: Debug> Debug for HashSet<T> {}
impl<T: Clone> Clone for HashSet<T> {}
impl<T> Default for HashSet<T> {}
impl<T: Eq + Hash> PartialEq for HashSet<T> {}
impl<T: Eq + Hash> Eq for HashSet<T> {}

impl<T: Debug> Debug for BinaryHeap<T> {}
impl<T: Clone> Clone for BinaryHeap<T> {}
impl<T: Ord> Default for BinaryHeap<T> {}

// ---- Box, Rc, Arc and their weak halves

macro_rules! pointer {
    ($name:ident) => {
        impl<T: ?Sized + Display> Display for $name<T> {}
        impl<T: ?Sized + Debug> Debug for $name<T> {}
        impl<T: Default> Default for $name<T> {}
        impl<T: ?Sized + PartialEq> PartialEq for $name<T> {}
        impl<T: ?Sized + Eq> Eq for $name<T> {}
        impl<T: ?Sized + PartialOrd> PartialOrd for $name<T> {}
        impl<T: ?Sized + Ord> Ord for $name<T> {}
        impl<T: ?Sized + Hash> Hash for $name<T> {}
    };
}
pointer!(Box);
pointer!(Rc);
pointer!(Arc);
impl<T: Clone> Clone for Box<T> {}
impl<T: ?Sized> Clone for Rc<T> {}
impl<T: ?Sized> Clone for Arc<T> {}
impl<T: ?Sized> Debug for rc::Weak<T> {}
impl<T: ?Sized> Clone for rc::Weak<T> {}
impl<T> Default for rc::Weak<T> {}
impl<T: ?Sized> Debug for sync::Weak<T> {}
impl<T: ?Sized> Clone for sync::Weak<T> {}
impl<T> Default for sync::Weak<T> {}

// ---- cells, locks and what they lend

impl<T: Copy + Debug> Debug for Cell<T> {}
impl<T: Copy> Clone for Cell<T> {}
impl<T: Default> Default for Cell<T> {}
impl<T: PartialEq + Copy> PartialEq for Cell<T> {}
impl<T: Eq + Copy> Eq for Cell<T> {}
impl<T: PartialOrd + Copy> PartialOrd for Cell<T> {}
impl<T: Ord + Copy> Ord for Cell<T> {}

lifted!(Debug, Clone, Default, PartialEq, Eq, PartialOrd, Ord of RefCell);
lifted!(Debug, Clone, PartialEq, Eq of OnceCell);
lifted!(Debug, Clone, PartialEq, Eq of OnceLock);
whatever!(Default whatever OnceCell);
whatever!(Default whatever OnceLock);
lifted!(Debug, Default of LazyCell);
lifted!(Debug, Default of LazyLock);
lifted!(Debug, Default of Mutex);
lifted!(Debug, Default of RwLock);
lifted!(Debug, Display of Ref);
lifted!(Debug, Display of RefMut);
lifted!(Debug, Display of MutexGuard);
lifted!(Debug, Display of RwLockReadGuard);
lifted!(Debug, Display of RwLockWriteGuard);
whatever!(Debug, Display whatever PoisonError);
whatever!(Debug, Display whatever TryLockError);
implement!(Debug, Default for Condvar, Once, AtomicBool, AtomicI8, AtomicI16, AtomicI32, AtomicI64,
           AtomicIsize, AtomicU8, AtomicU16, AtomicU32, AtomicU64, AtomicUsize);
implement!(Debug for Barrier, BarrierWaitResult);
implement!(Debug, Clone, Copy, PartialEq, Eq for WaitTimeoutResult);
implement!(Debug, Clone, Copy, PartialEq, Eq, Hash for std::sync::atomic::Ordering);

// ---- channels

whatever!(Debug, Clone whatever Sender);
whatever!(Debug, Clone whatever SyncSender);
whatever!(Debug whatever Receiver);
whatever!(Debug, Display whatever SendError);
whatever!(Debug, Display whatever TrySendError);
lifted!(Clone, Copy, PartialEq, Eq of SendError);
lifted!(Clone, Copy, PartialEq, Eq of TrySendError);
implement!(Display, Debug, Clone, Copy, PartialEq, Eq for RecvError, TryRecvError, RecvTimeoutError);

// ---- hashing

impl Hasher for DefaultHasher {}
implement!(Debug, Clone, Default for DefaultHasher);
// (each of these is, at run time, the hasher that it refers to or holds)
impl<H: ?Sized + Hasher> Hasher for &mut H {}
impl<H: ?Sized + Hasher> Hasher for Box<H> {}

// ---- time

implement!(Debug, Clone, Copy, Default, PartialEq, Eq, PartialOrd, Ord, Hash for Duration);
implement!(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash for Instant, SystemTime);
implement!(Display, Debug, Clone for SystemTimeError);

// ---- paths and files

implement!(Debug, PartialEq, Eq, PartialOrd, Ord, Hash for Path, OsStr);
implement!(Debug, Clone, Default, PartialEq, Eq, PartialOrd, Ord, Hash for PathBuf, OsString);
implement!(Display, Debug for path::Display);
implement!(Display, Debug, Clone, PartialEq, Eq for StripPrefixError);
implement!(Debug for File, DirEntry, Stdin, Stdout, Stderr, StdinLock, StdoutLock, StderrLock);
implement!(Debug, Clone for OpenOptions, Metadata);
implement!(Debug, Clone, Copy, PartialEq, Eq, Hash for FileType);
lifted!(Debug of BufReader);
lifted!(Debug of BufWriter);
lifted!(Debug, Clone, Default, PartialEq, Eq of Cursor);

// ---- errors

implement!(Display, Debug for io::Error, BorrowError, BorrowMutError);
implement!(Display, Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash for io::ErrorKind);
implement!(Display, Debug, Clone, Copy, Default, PartialEq, Eq, PartialOrd, Ord, Hash for fmt::Error);
implement!(Display, Debug, Clone, PartialEq, Eq for ParseIntError, ParseFloatError, FromUtf8Error, VarError);
implement!(Display, Debug, Clone, PartialEq, Eq for ParseBoolError, ParseCharError);
implement!(Display, Debug, Clone, Copy, PartialEq, Eq for CharTryFromError, TryFromCharError);
implement!(Display, Debug, Clone, Copy, PartialEq, Eq for TryFromIntError, Utf8Error);
implement!(Display, Debug, Clone, Copy for TryFromSliceError);

// ---- threads and other programs

implement!(Debug, Clone for Thread);
implement!(Debug, Clone, Copy, PartialEq, Eq, Hash for ThreadId);
implement!(Debug for thread::Builder, Command, Stdio, Child, ChildStdin, ChildStdout, ChildStderr);
whatever!(Debug whatever JoinHandle);
whatever!(Debug whatever ScopedJoinHandle);
whatever!(Debug whatever LocalKey);
implement!(Debug for thread::Scope);
// what a panic is carried in: shown as `Any { .. }`, whatever it holds
implement!(Debug for Box<dyn Any + Send>);
implement!(Display, Debug, Clone, Copy, Default, PartialEq, Eq for ExitStatus);
implement!(Debug, Clone, PartialEq, Eq for Output);

// ---- errors, readers and writers

implement!(Error for io::Error, fmt::Error, ParseIntError, ParseFloatError, TryFromIntError,
           TryFromSliceError, Utf8Error, FromUtf8Error, StripPrefixError, BorrowError,
           BorrowMutError, SystemTimeError, RecvError, TryRecvError, RecvTimeoutError, VarError);
whatever!(Error whatever PoisonError);
whatever!(Error whatever TryLockError);
whatever!(Error whatever SendError);
whatever!(Error whatever TrySendError);
impl<T: ?Sized + Error> Error for &T {}

implement!(Read for File, Stdin, StdinLock, ChildStdout, ChildStderr, &[u8]);
implement!(Read for &File, &Stdin, Arc<File>);
impl<R: Read> Read for BufReader<R> {}
impl<T: AsRef<[u8]>> Read for Cursor<T> {}
impl<R: ?Sized + Read> Read for &mut R {}
impl<R: ?Sized + Read> Read for Box<R> {}

implement!(BufRead for StdinLock, &[u8]);
impl<R: Read> BufRead for BufReader<R> {}
impl<T: AsRef<[u8]>> BufRead for Cursor<T> {}
impl<B: ?Sized + BufRead> BufRead for &mut B {}
impl<B: ?Sized + BufRead> BufRead for Box<B> {}

implement!(Write for File, Stdout, Stderr, StdoutLock, StderrLock, ChildStdin, Vec<u8>, &mut [u8]);
implement!(Write for &File, &Stdout, &Stderr, Arc<File>);
impl<W: Write> Write for BufWriter<W> {}
impl Write for Cursor<Vec<u8>> {}
impl Write for Cursor<&mut Vec<u8>> {}
impl Write for Cursor<&mut [u8]> {}
impl<W: ?Sized + Write> Write for &mut W {}
impl<W: ?Sized + Write> Write for Box<W> {}

// ---- what owns what a reference lends

impl ToOwned for str { type Owned = String; }
impl<T: Clone> ToOwned for [T] { type Owned = Vec<T>; }
impl ToOwned for Path { type Owned = PathBuf; }
impl ToOwned for OsStr { type Owned = OsString; }
impl<T: Clone> ToOwned for T { type Owned = T; }

// ---- what can be shown is written out as text

impl<T: ?Sized + Display> ToString for T {}

// ---- one thing made from another

// Anything is made From itself; what a thing is made From is made Into it;
// and what can be made can be tried, and does not fail: `Infallible`, the
// error of that, is `!`.
impl<T> From<T> for T {}
impl<T, U: From<T>> Into<U> for T {}
impl<T, U: Into<T>> TryFrom<U> for T { type Error = Infallible; }
impl<T, U: TryFrom<T>> TryInto<U> for T { type Error = U::Error; }

// A number From one that it holds every value of, and From a bool; a char
// and the numbers that hold one.
macro_rules! made_from {
    ($from:ty => $($to:ty),+) => {$(
        impl From<$from> for $to {}
    )+};
}
made_from!(u8 => u16, u32, u64, u128, usize, i16, i32, i64, i128, isize, f32, f64, char);
made_from!(u16 => u32, u64, u128, usize, i32, i64, i128, f32, f64);
made_from!(u32 => u64, u128, i64, i128, f64);
made_from!(u64 => u128, i128);
made_from!(i8 => i16, i32, i64, i128, isize, f32, f64);
made_from!(i16 => i32, i64, i128, isize, f32, f64);
made_from!(i32 => i64, i128, f64);
made_from!(i64 => i128);
made_from!(f32 => f64);
made_from!(bool => u8, u16, u32, u64, u128, usize, i8, i16, i32, i64, i128, isize, f32, f64);
made_from!(char => u32, u64, u128, String);

// And tried From one that it may not hold: a number, and a bool.
macro_rules! tried_from {
    ($from:ty => $($to:ty),+) => {$(
        impl TryFrom<$from> for $to { type Error = TryFromIntError; }
    )+};
}
tried_from!(u8 => i8, bool);
tried_from!(u16 => u8, i8, i16, isize, bool);
tried_from!(u32 => u8, u16, usize, i8, i16, i32, isize, bool);
tried_from!(u64 => u8, u16, u32, usize, i8, i16, i32, i64, isize, bool);
tried_from!(u128 => u8, u16, u32, u64, usize, i8, i16, i32, i64, i128, isize, bool);
tried_from!(usize => u8, u16, u32, u64, u128, i8, i16, i32, i64, i128, isize);
tried_from!(i8 => u8, u16, u32, u64, u128, usize, bool);
tried_from!(i16 => u8, u16, u32, u64, u128, usize, i8, bool);
tried_from!(i32 => u8, u16, u32, u64, u128, usize, i8, i16, isize, bool);
tried_from!(i64 => u8, u16, u32, u64, u128, usize, i8, i16, i32, isize, bool);
tried_from!(i128 => u8, u16, u32, u64, u128, usize, i8, i16, i32, i64, isize, bool);
tried_from!(isize => u8, u16, u32, u64, u128, usize, i8, i16, i32, i64, i128);

// A char is tried From a number that may be no char, and a small number
// From a char that may be too far on.
impl TryFrom<u32> for char { type Error = CharTryFromError; }
impl TryFrom<char> for u8 { type Error = TryFromCharError; }
impl TryFrom<char> for u16 { type Error = TryFromCharError; }
impl TryFrom<char> for usize { type Error = TryFromCharError; }

// An array is tried From a row, which may not be as long; and text From
// bytes, which may not be text.
impl<T: Copy, const N: usize> TryFrom<&[T]> for [T; N] { type Error = TryFromSliceError; }
impl<T: Copy, const N: usize> TryFrom<&mut [T]> for [T; N] { type Error = TryFromSliceError; }
impl<T, const N: usize> TryFrom<&[T]> for &[T; N] { type Error = TryFromSliceError; }
impl<T, const N: usize> TryFrom<&mut [T]> for &mut [T; N] { type Error = TryFromSliceError; }
impl<T, const N: usize> TryFrom<Vec<T>> for [T; N] { type Error = Vec<T>; }
impl TryFrom<Vec<u8>> for String { type Error = FromUtf8Error; }

// Text, and what holds text.
impl From<&str> for String {}
impl From<&mut str> for String {}
impl From<&String> for String {}
impl From<Box<str>> for String {}
impl From<&str> for Vec<u8> {}
impl From<String> for Vec<u8> {}
macro_rules! of_text {
    ($($holder:ident),+) => {$(
        impl From<&str> for $holder<str> {}
        impl From<&mut str> for $holder<str> {}
        impl From<String> for $holder<str> {}
    )+};
}
of_text!(Box, Rc, Arc);
impl From<Box<str>> for Box<[u8]> {}
impl<T: ?Sized + AsRef<OsStr>> From<&T> for PathBuf {}
impl From<String> for PathBuf {}
impl From<OsString> for PathBuf {}
impl<T: ?Sized + AsRef<OsStr>> From<&T> for OsString {}
impl From<String> for OsString {}
impl From<PathBuf> for OsString {}

// What holds one value is made From it.
macro_rules! holding {
    ($($holder:ident),+) => {$(
        impl<T> From<T> for $holder<T> {}
    )+};
}
holding!(Option, Box, Rc, Arc, Cell, RefCell, OnceCell, LazyCell, Mutex, RwLock, OnceLock, LazyLock);
impl<T: ?Sized> From<Box<T>> for Rc<T> {}
impl<T: ?Sized> From<Box<T>> for Arc<T> {}
impl From<bool> for AtomicBool {}
impl From<i8> for AtomicI8 {}
impl From<i16> for AtomicI16 {}
impl From<i32> for AtomicI32 {}
impl From<i64> for AtomicI64 {}
impl From<isize> for AtomicIsize {}
impl From<u8> for AtomicU8 {}
impl From<u16> for AtomicU16 {}
impl From<u32> for AtomicU32 {}
impl From<u64> for AtomicU64 {}
impl From<usize> for AtomicUsize {}

// Rows and the other collections.
impl<T: Clone> From<&[T]> for Vec<T> {}
impl<T: Clone> From<&mut [T]> for Vec<T> {}
impl<T, const N: usize> From<[T; N]> for Vec<T> {}
impl<T: Clone, const N: usize> From<&[T; N]> for Vec<T> {}
impl<T: Clone, const N: usize> From<&mut [T; N]> for Vec<T> {}
impl<T> From<Box<[T]>> for Vec<T> {}
impl<T> From<VecDeque<T>> for Vec<T> {}
impl<T> From<BinaryHeap<T>> for Vec<T> {}
impl<T> From<Vec<T>> for VecDeque<T> {}
impl<T, const N: usize> From<[T; N]> for VecDeque<T> {}
impl<T: Ord> From<Vec<T>> for BinaryHeap<T> {}
impl<T: Ord, const N: usize> From<[T; N]> for BinaryHeap<T> {}
impl<T, const N: usize> From<[T; N]> for LinkedList<T> {}
impl<T: Eq + Hash, const N: usize> From<[T; N]> for HashSet<T> {}
impl<T: Ord, const N: usize> From<[T; N]> for BTreeSet<T> {}
impl<K: Eq + Hash, V, const N: usize> From<[(K, V); N]> for HashMap<K, V> {}
impl<K: Ord, V, const N: usize> From<[(K, V); N]> for BTreeMap<K, V> {}
macro_rules! of_a_row {
    ($($holder:ident),+) => {$(
        impl<T> From<Vec<T>> for $holder<[T]> {}
        impl<T, const N: usize> From<[T; N]> for $holder<[T]> {}
        impl<T: Clone> From<&[T]> for $holder<[T]> {}
        impl<T: Clone> From<&mut [T]> for $holder<[T]> {}
    )+};
}
of_a_row!(Box, Rc, Arc);

// A `Box<dyn Error>` From any error, and From the text of one.
impl<E: Error> From<E> for Box<dyn Error> {}
impl From<&str> for Box<dyn Error> {}
impl From<String> for Box<dyn Error> {}
impl From<io::ErrorKind> for io::Error {}

// What a child process reads and writes: a file, or the pipe of another.
impl From<File> for Stdio {}
impl From<ChildStdin> for Stdio {}
impl From<ChildStdout> for Stdio {}
impl From<ChildStderr> for Stdio {}

// What is read from text.
implement!(Error for ParseBoolError, ParseCharError, CharTryFromError, TryFromCharError);
macro_rules! read_from_text {
    ($failure:ty; $($number:ty),+) => {$(
        impl FromStr for $number { type Err = $failure; }
    )+};
}
read_from_text!(ParseIntError; u8, u16, u32, u64, u128, usize, i8, i16, i32, i64, i128, isize);
read_from_text!(ParseFloatError; f32, f64);
read_from_text!(ParseBoolError; bool);
read_from_text!(ParseCharError; char);
read_from_text!(Infallible; String, PathBuf, OsString);

// ---- what can be read as what

impl<T: ?Sized + AsRef<U>, U: ?Sized> AsRef<U> for &T {}
impl<T: ?Sized + AsRef<U>, U: ?Sized> AsRef<U> for &mut T {}
impl<T: ?Sized + AsMut<U>, U: ?Sized> AsMut<U> for &mut T {}
macro_rules! as_itself {
    ($($holder:ident),+) => {$(
        impl<T: ?Sized> AsRef<T> for $holder<T> {}
    )+};
}
as_itself!(Box, Rc, Arc);
impl<T: ?Sized> AsMut<T> for Box<T> {}
impl AsRef<str> for str {}
impl AsRef<str> for String {}
impl AsMut<str> for str {}
impl AsMut<str> for String {}
impl AsRef<[u8]> for str {}
impl AsRef<[u8]> for String {}
impl<T> AsRef<[T]> for [T] {}
impl<T> AsRef<[T]> for Vec<T> {}
impl<T> AsRef<Vec<T>> for Vec<T> {}
impl<T, const N: usize> AsRef<[T]> for [T; N] {}
impl<T> AsMut<[T]> for [T] {}
impl<T> AsMut<[T]> for Vec<T> {}
impl<T> AsMut<Vec<T>> for Vec<T> {}
impl<T, const N: usize> AsMut<[T]> for [T; N] {}
macro_rules! as_a_path {
    ($($text:ty),+) => {$(
        impl AsRef<OsStr> for $text {}
        impl AsRef<Path> for $text {}
    )+};
}
as_a_path!(str, String, OsStr, OsString, Path, PathBuf);

// ---- what lends what

impl<T: ?Sized> Borrow<T> for T {}
impl<T: ?Sized> Borrow<T> for &T {}
impl<T: ?Sized> Borrow<T> for &mut T {}
impl<T: ?Sized> Borrow<T> for Box<T> {}
impl<T: ?Sized> Borrow<T> for Rc<T> {}
impl<T: ?Sized> Borrow<T> for Arc<T> {}
impl Borrow<str> for String {}
impl<T> Borrow<[T]> for Vec<T> {}
impl<T, const N: usize> Borrow<[T]> for [T; N] {}
impl Borrow<Path> for PathBuf {}
impl Borrow<OsStr> for OsString {}

impl<T: ?Sized> BorrowMut<T> for T {}
impl<T: ?Sized> BorrowMut<T> for &mut T {}
impl<T: ?Sized> BorrowMut<T> for Box<T> {}
impl BorrowMut<str> for String {}
impl<T> BorrowMut<[T]> for Vec<T> {}
impl<T, const N: usize> BorrowMut<[T]> for [T; N] {}

// ---- what is behind what: `*x`, and where a method is looked for next

impl<T: ?Sized> Deref for &T { type Target = T; }
impl<T: ?Sized> Deref for &mut T { type Target = T; }
impl<T: ?Sized> DerefMut for &mut T {}
impl<T: ?Sized> Deref for Box<T> { type Target = T; }
impl<T: ?Sized> DerefMut for Box<T> {}
impl<T: ?Sized> Deref for Rc<T> { type Target = T; }
impl<T: ?Sized> Deref for Arc<T> { type Target = T; }
impl Deref for String { type Target = str; }
impl DerefMut for String {}
impl<T> Deref for Vec<T> { type Target = [T]; }
impl<T> DerefMut for Vec<T> {}
impl Deref for PathBuf { type Target = Path; }
impl DerefMut for PathBuf {}
impl Deref for OsString { type Target = OsStr; }
impl DerefMut for OsString {}
impl<T: ?Sized> Deref for Ref<T> { type Target = T; }
impl<T: ?Sized> Deref for RefMut<T> { type Target = T; }
impl<T: ?Sized> DerefMut for RefMut<T> {}
impl<T: ?Sized> Deref for MutexGuard<T> { type Target = T; }
impl<T: ?Sized> DerefMut for MutexGuard<T> {}
impl<T: ?Sized> Deref for RwLockReadGuard<T> { type Target = T; }
impl<T: ?Sized> Deref for RwLockWriteGuard<T> { type Target = T; }
impl<T: ?Sized> DerefMut for RwLockWriteGuard<T> {}
impl<T> Deref for LazyCell<T> { type Target = T; }
impl<T> DerefMut for LazyCell<T> {}
impl<T> Deref for LazyLock<T> { type Target = T; }
impl<T> DerefMut for LazyLock<T> {}
// (what a panic is carried in is a type of its own here, and no Box)
impl Deref for Box<dyn Any + Send> { type Target = dyn Any + Send; }
impl DerefMut for Box<dyn Any + Send> {}

// ---- what anything is

impl<T: ?Sized> Any for T {}

// ---- sums and products: of numbers, of references to them, and of what
// may hold one

macro_rules! summed {
    ($($number:ty),+) => {$(
        impl Sum for $number {}
        impl Sum<&$number> for $number {}
        impl Product for $number {}
        impl Product<&$number> for $number {}
    )+};
}
summed!(i8, i16, i32, i64, i128, isize, u8, u16, u32, u64, u128, usize, f32, f64);
impl Sum for Duration {}
impl Sum<&Duration> for Duration {}
impl<T: Sum<U>, U> Sum<Option<U>> for Option<T> {}
impl<T: Sum<U>, U, E> Sum<Result<U, E>> for Result<T, E> {}
impl<T: Product<U>, U> Product<Option<U>> for Option<T> {}
impl<T: Product<U>, U, E> Product<Result<U, E>> for Result<T, E> {}

// ---- what the items of an iterator are added to, and what is made of them

macro_rules! grown {
    ($($name:ident),+) => {$(
        impl<T> Extend<T> for $name<T> {}
        impl<T: Copy> Extend<&T> for $name<T> {}
        impl<T> FromIterator<T> for $name<T> {}
    )+};
}
grown!(Vec, VecDeque, LinkedList);
macro_rules! grown_in_order {
    ($($name:ident),+) => {$(
        impl<T: Ord> Extend<T> for $name<T> {}
        impl<T: Ord + Copy> Extend<&T> for $name<T> {}
        impl<T: Ord> FromIterator<T> for $name<T> {}
    )+};
}
grown_in_order!(BinaryHeap, BTreeSet);
impl<T: Eq + Hash> Extend<T> for HashSet<T> {}
impl<T: Eq + Hash + Copy> Extend<&T> for HashSet<T> {}
impl<T: Eq + Hash> FromIterator<T> for HashSet<T> {}
impl<K: Eq + Hash, V> Extend<(K, V)> for HashMap<K, V> {}
impl<K: Eq + Hash + Copy, V: Copy> Extend<(&K, &V)> for HashMap<K, V> {}
impl<K: Eq + Hash, V> FromIterator<(K, V)> for HashMap<K, V> {}
impl<K: Ord, V> Extend<(K, V)> for BTreeMap<K, V> {}
impl<K: Ord + Copy, V: Copy> Extend<(&K, &V)> for BTreeMap<K, V> {}
impl<K: Ord, V> FromIterator<(K, V)> for BTreeMap<K, V> {}

// text, of chars and of pieces of text; a path, of its parts
macro_rules! text_of {
    ($($piece:ty),+) => {$(
        impl Extend<$piece> for String {}
        impl FromIterator<$piece> for String {}
        impl FromIterator<$piece> for Box<str> {}
    )+};
}
text_of!(char, &char, &str, String, Box<str>);
impl<P: AsRef<Path>> Extend<P> for PathBuf {}
impl<P: AsRef<Path>> FromIterator<P> for PathBuf {}
impl Extend<OsString> for OsString {}
impl Extend<&OsStr> for OsString {}
impl FromIterator<OsString> for OsString {}
impl FromIterator<&OsStr> for OsString {}

// a row that is held in a Box, an Rc or an Arc; all that the Somes or the
// Oks hold, or the first that is neither; nothing at all, of nothings; and
// two collections at once, of pairs
impl<T> FromIterator<T> for Box<[T]> {}
impl<T> FromIterator<T> for Rc<[T]> {}
impl<T> FromIterator<T> for Arc<[T]> {}
impl<A, V: FromIterator<A>> FromIterator<Option<A>> for Option<V> {}
impl<A, E, V: FromIterator<A>> FromIterator<Result<A, E>> for Result<V, E> {}
impl Extend<()> for () {}
impl FromIterator<()> for () {}
impl<A: Extend<T>, B: Extend<U>, T, U> Extend<(T, U)> for (A, B) {}
impl<A: Default + Extend<T>, B: Default + Extend<U>, T, U> FromIterator<(T, U)> for (A, B) {}

// ---- what is indexed by what

// A row by a place gives the element there, and by a range of places the
// part of the row that those are. Text is indexed by ranges only.
macro_rules! parts {
    ($($range:ty),+) => {$(
        impl<T> SliceIndex<[T]> for $range { type Output = [T]; }
        impl SliceIndex<str> for $range { type Output = str; }
    )+};
}
impl<T> SliceIndex<[T]> for usize { type Output = T; }
parts!(Range<usize>, RangeInclusive<usize>, RangeFrom<usize>, RangeTo<usize>,
       RangeToInclusive<usize>, RangeFull);

impl<T, I: SliceIndex<[T]>> Index<I> for [T] { type Output = I::Output; }
impl<T, I: SliceIndex<[T]>> IndexMut<I> for [T] {}
impl<T, I: SliceIndex<[T]>> Index<I> for Vec<T> { type Output = I::Output; }
impl<T, I: SliceIndex<[T]>> IndexMut<I> for Vec<T> {}
impl<T, I: SliceIndex<[T]>, const N: usize> Index<I> for [T; N] { type Output = I::Output; }
impl<T, I: SliceIndex<[T]>, const N: usize> IndexMut<I> for [T; N] {}
impl<I: SliceIndex<str>> Index<I> for str { type Output = I::Output; }
impl<I: SliceIndex<str>> IndexMut<I> for str {}
impl<I: SliceIndex<str>> Index<I> for String { type Output = I::Output; }
impl<I: SliceIndex<str>> IndexMut<I> for String {}
// (the whole of an OsString, and no part of it)
impl Index<RangeFull> for OsString { type Output = OsStr; }
impl IndexMut<RangeFull> for OsString {}

// A map by a reference to what its keys lend, to be read: there is no
// IndexMut for one. A queue by a place.
impl<K: Eq + Hash + Borrow<Q>, Q: Eq + Hash + ?Sized, V> Index<&Q> for HashMap<K, V> { type Output = V; }
impl<K: Borrow<Q> + Ord, Q: Ord + ?Sized, V> Index<&Q> for BTreeMap<K, V> { type Output = V; }
impl<T> Index<usize> for VecDeque<T> { type Output = T; }
impl<T> IndexMut<usize> for VecDeque<T> {}

// ---- one kind of thing compared with another
//
// Each of these is an impl that the library has for the two types exactly as
// they are written here: `String == &str` is one, and `&String == str` is
// not. (What two references say of each other is above, with the references.)

// LEFT and RIGHT have each of TRAITS for the other.
macro_rules! either_way {
    ($($trait:ident),+; $left:ty, $right:ty) => {
        $(
            impl $trait<$right> for $left {}
            impl $trait<$left> for $right {}
        )+
    };
}

// text
either_way!(PartialEq; String, str);
either_way!(PartialEq; String, &str);

// a Vec, an array and a slice of things that compare
impl<T: PartialEq<U>, U> PartialEq<[U]> for Vec<T> {}
impl<T: PartialEq<U>, U> PartialEq<&[U]> for Vec<T> {}
impl<T: PartialEq<U>, U> PartialEq<&mut [U]> for Vec<T> {}
impl<T: PartialEq<U>, U, const N: usize> PartialEq<[U; N]> for Vec<T> {}
impl<T: PartialEq<U>, U, const N: usize> PartialEq<&[U; N]> for Vec<T> {}
impl<T: PartialEq<U>, U> PartialEq<Vec<U>> for [T] {}
impl<T: PartialEq<U>, U> PartialEq<Vec<U>> for &[T] {}
impl<T: PartialEq<U>, U> PartialEq<Vec<U>> for &mut [T] {}
impl<T: PartialEq<U>, U, const N: usize> PartialEq<[U]> for [T; N] {}
impl<T: PartialEq<U>, U, const N: usize> PartialEq<&[U]> for [T; N] {}
impl<T: PartialEq<U>, U, const N: usize> PartialEq<&mut [U]> for [T; N] {}
impl<T: PartialEq<U>, U, const N: usize> PartialEq<[U; N]> for [T] {}
impl<T: PartialEq<U>, U, const N: usize> PartialEq<[U; N]> for &[T] {}
impl<T: PartialEq<U>, U, const N: usize> PartialEq<[U; N]> for &mut [T] {}

// a VecDeque, with any of those on its right
impl<T: PartialEq<U>, U> PartialEq<Vec<U>> for VecDeque<T> {}
impl<T: PartialEq<U>, U> PartialEq<&[U]> for VecDeque<T> {}
impl<T: PartialEq<U>, U> PartialEq<&mut [U]> for VecDeque<T> {}
impl<T: PartialEq<U>, U, const N: usize> PartialEq<[U; N]> for VecDeque<T> {}
impl<T: PartialEq<U>, U, const N: usize> PartialEq<&[U; N]> for VecDeque<T> {}
impl<T: PartialEq<U>, U, const N: usize> PartialEq<&mut [U; N]> for VecDeque<T> {}

// paths, with each other and with the text of the system: equal, and in order
either_way!(PartialEq, PartialOrd; PathBuf, Path);
either_way!(PartialEq, PartialOrd; PathBuf, &Path);
either_way!(PartialEq, PartialOrd; PathBuf, OsStr);
either_way!(PartialEq, PartialOrd; PathBuf, &OsStr);
either_way!(PartialEq, PartialOrd; PathBuf, OsString);
either_way!(PartialEq, PartialOrd; Path, OsStr);
either_way!(PartialEq, PartialOrd; Path, &OsStr);
either_way!(PartialEq, PartialOrd; Path, OsString);
either_way!(PartialEq, PartialOrd; &Path, OsStr);
either_way!(PartialEq, PartialOrd; &Path, OsString);
either_way!(PartialEq, PartialOrd; OsString, OsStr);
either_way!(PartialEq, PartialOrd; OsString, &OsStr);

// and with a program's text: equal, but in no order
either_way!(PartialEq; PathBuf, str);
either_way!(PartialEq; PathBuf, String);
either_way!(PartialEq; Path, str);
either_way!(PartialEq; Path, String);
either_way!(PartialEq; OsString, str);
either_way!(PartialEq; OsString, &str);
either_way!(PartialEq; OsStr, str);
impl PartialOrd<str> for OsStr {}
impl PartialOrd<str> for OsString {}

// ---- operators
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

// text is added to a String, which is what comes of it
impl Add<&str> for String { type Output = String; }
impl AddAssign<&str> for String {}

// a length of time, and a moment
impl Add for Duration { type Output = Duration; }
impl Sub for Duration { type Output = Duration; }
impl Mul<u32> for Duration { type Output = Duration; }
impl Mul<Duration> for u32 { type Output = Duration; }
impl Div<u32> for Duration { type Output = Duration; }
impl AddAssign for Duration {}
impl SubAssign for Duration {}
impl MulAssign<u32> for Duration {}
impl DivAssign<u32> for Duration {}

impl Add<Duration> for Instant { type Output = Instant; }
impl Sub<Duration> for Instant { type Output = Instant; }
impl Sub for Instant { type Output = Duration; }
impl AddAssign<Duration> for Instant {}
impl SubAssign<Duration> for Instant {}

impl Add<Duration> for SystemTime { type Output = SystemTime; }
impl Sub<Duration> for SystemTime { type Output = SystemTime; }
impl AddAssign<Duration> for SystemTime {}
impl SubAssign<Duration> for SystemTime {}

// two sets, each behind a `&`, make a third
macro_rules! of_hash_sets {
    ($($trait:ident),+) => {$(
        impl<T: Eq + Hash + Clone> $trait<&HashSet<T>> for &HashSet<T> { type Output = HashSet<T>; }
    )+};
}

macro_rules! of_ordered_sets {
    ($($trait:ident),+) => {$(
        impl<T: Ord + Clone> $trait<&BTreeSet<T>> for &BTreeSet<T> { type Output = BTreeSet<T>; }
    )+};
}

of_hash_sets!(BitOr, BitAnd, BitXor, Sub);
of_ordered_sets!(BitOr, BitAnd, BitXor, Sub);
