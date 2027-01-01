// The standard library, as far as it is declared in Rust itself: the crate
// `std`. The compiler reads this file when it is built, with what reads a
// program, and a module that is declared here is read from its file under
// std/, as the file of a program's module is (docs/adr/0024).
//
// Most functions here have no body. One is declared so that the compiler
// knows its signature, and what a call of it becomes is said beside it,
// `#[lisp = "vec-push"]`, or in src/library/builtins*.lisp (docs/adr/0025).
// One that has a body is compiled where a program calls it, for the types
// that it is called with (docs/adr/0026); and the body of a method that a
// trait provides, `ne` beside `eq`, is what each impl that a program writes
// has for it, as it would be of a trait of the program's.
//
// Each thing is in the module where Rust's library has it, and a second
// path to it is a `pub use`. A type whose values are Lisp's own is declared
// for its name and its parameters, and `#[lisp = "..."]` says which of
// Lisp's it is: `#[lisp = "hash-map"] pub struct HashMap<K, V>;`. The
// compiler will not be built with one that Lisp knows nothing of, or with
// one of Lisp's that nothing here declares.
//
// `#[core]` and `#[alloc]` on a module say that Rust's `core` and `alloc`
// have the module too. On one thing in a module, they and `#[std]` say that
// only those crates have it: `#[std] pub struct Instant;`, in `time`.
//
// What Rust's library has and this one has not is declared as well, where
// it is known to be missing, for its name and no more: `unsupported!` writes
// each as `#[unsupported]`. A program that names one is told that nothing is
// made of it here; one that names what neither library has is told what
// rustc tells it.
//
// A trait that is `#[open]` is as one of a program's is: what its methods do
// is written in Rust, for a type of the library's too, and a call of one is a
// call of the Lisp function that it has. `Future` is one.
//
// Which of the library's types implement which of its traits is said here
// too (docs/adr/0021). An impl here that has no functions says that what the
// trait's methods do for the type is built in. One that is generic may have
// them, in Rust: `impl<T> Future for Ready<T>`. tests/impls.py asks rustc about each
// pair of a type and a trait, and tests/impls.lisp holds what is here to
// its answers. An impl is written with its type, where the type is one that
// a module of the library declares, and with its trait where it is for a
// type that the language has: a number, a reference, a row, a tuple.

// ------------------------------------------------------------------
// What writes many impls at once, in any module. (A macro is known in every
// module that is declared after it.)

// TRAITS for TYPES: each of the traits, for each of the types.
macro_rules! implement {
    ($($trait:ident),+ for $first:ty, $($rest:ty),+) => {
        implement!($($trait),+ for $first);
        implement!($($trait),+ for $($rest),+);
    };
    ($($trait:ident),+ for $ty:ty) => { $(impl $trait for $ty {})+ };
}

// What goes through something, by the name that Rust has for it: NAME and its
// parameters, and what it gives. Each is an iterator, as every iterator is
// here, and so all of them are one type.
macro_rules! iterators {
    ($($name:ident<$($life:lifetime)? $(,)? $($param:ident),*> of $item:ty;)+) => {
        $( pub type $name<$($life,)? $($param),*> = crate::vec::IntoIter<$item>; )+
    };
}

// TRAITS of NAME<T>: each trait for NAME<T>, where T has it.
macro_rules! lifted {
    ($($trait:ident),+ of $name:ident) => { $(impl<T: $trait> $trait for $name<T> {})+ };
}

// NAME..: what a guard shows is what it guards, which can be a slice or a str.
macro_rules! guarding {
    ($($name:ident),+) => {
        $(impl<T: ?Sized + Debug> Debug for $name<T> {}
        impl<T: ?Sized + Display> Display for $name<T> {})+
    };
}

// TRAITS whatever NAME<T>: each trait for NAME<T>, with nothing asked of T.
macro_rules! whatever {
    ($($trait:ident),+ whatever $name:ident) => { $(impl<T> $trait for $name<T> {})+ };
}

// TRAITS of NAME<T, E>: each trait for NAME<T, E>, where both have it.
macro_rules! of_both {
    ($($trait:ident),+ of $name:ident) => { $(impl<T: $trait, E: $trait> $trait for $name<T, E> {})+ };
}

// TRAITS: each trait for the tuples that the library has it for, up to
// twelve long.
macro_rules! tuple {
    ($trait:ident: $($name:ident),+) => { impl<$($name: $trait),+> $trait for ($($name,)+) {} };
}
macro_rules! tuples {
    ($($trait:ident),+) => {$(
        tuple!($trait: A);
        tuple!($trait: A, B);
        tuple!($trait: A, B, C);
        tuple!($trait: A, B, C, D);
        tuple!($trait: A, B, C, D, E);
        tuple!($trait: A, B, C, D, E, F);
        tuple!($trait: A, B, C, D, E, F, G);
        tuple!($trait: A, B, C, D, E, F, G, H);
        tuple!($trait: A, B, C, D, E, F, G, H, I);
        tuple!($trait: A, B, C, D, E, F, G, H, I, J);
        tuple!($trait: A, B, C, D, E, F, G, H, I, J, K);
        tuple!($trait: A, B, C, D, E, F, G, H, I, J, K, L);
    )+};
}
// (One of any length is Clone and Copy where what is in it is: here, up to
// sixteen.)
macro_rules! long_tuples {
    ($($trait:ident),+) => {$(
        tuple!($trait: A, B, C, D, E, F, G, H, I, J, K, L, M);
        tuple!($trait: A, B, C, D, E, F, G, H, I, J, K, L, M, N);
        tuple!($trait: A, B, C, D, E, F, G, H, I, J, K, L, M, N, O);
        tuple!($trait: A, B, C, D, E, F, G, H, I, J, K, L, M, N, O, P);
    )+};
}

// TRAITS: each trait for the functions, `fn(A, B) -> R`, of up to twelve
// parameters.
macro_rules! function {
    ($trait:ident: $($name:ident),*) => { impl<R, $($name),*> $trait for fn($($name),*) -> R {} };
}
macro_rules! functions {
    ($($trait:ident),+) => {$(
        function!($trait:);
        function!($trait: A);
        function!($trait: A, B);
        function!($trait: A, B, C);
        function!($trait: A, B, C, D);
        function!($trait: A, B, C, D, E);
        function!($trait: A, B, C, D, E, F);
        function!($trait: A, B, C, D, E, F, G);
        function!($trait: A, B, C, D, E, F, G, H);
        function!($trait: A, B, C, D, E, F, G, H, I);
        function!($trait: A, B, C, D, E, F, G, H, I, J);
        function!($trait: A, B, C, D, E, F, G, H, I, J, K);
        function!($trait: A, B, C, D, E, F, G, H, I, J, K, L);
    )+};
}

// What a Box, an Rc and an Arc have alike.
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
        // text, and a row, that is held in one
        impl From<&str> for $name<str> {}
        impl From<&mut str> for $name<str> {}
        impl From<String> for $name<str> {}
        impl<T> From<Vec<T>> for $name<[T]> {}
        impl<T, const N: usize> From<[T; N]> for $name<[T]> {}
        impl<T: Clone> From<&[T]> for $name<[T]> {}
        impl<T: Clone> From<&mut [T]> for $name<[T]> {}
        impl<T> FromIterator<T> for $name<[T]> {}
        // and it can be read as what it holds
        impl<T: ?Sized> AsRef<T> for $name<T> {}
        impl<T: ?Sized> Borrow<T> for $name<T> {}
    };
}

// What the items of an iterator are added to, one after another, and what
// is made of them.
macro_rules! grown {
    ($($name:ident),+) => {$(
        impl<T> Extend<T> for $name<T> {}
        impl<T: Copy> Extend<&T> for $name<T> {}
        impl<T> FromIterator<T> for $name<T> {}
    )+};
}
// And what keeps them in their order.
macro_rules! grown_in_order {
    ($($name:ident),+) => {$(
        impl<T: Ord> Extend<T> for $name<T> {}
        impl<T: Ord + Copy> Extend<&T> for $name<T> {}
        impl<T: Ord> FromIterator<T> for $name<T> {}
    )+};
}

// What several owners share, which NAME counts, and HALF, which looks at it
// and owns nothing of it: an Rc with its Weak, and an Arc with its own.
macro_rules! counted {
    ($name:ident, $half:ident) => {
        impl<T> $name<T> {
            #[lisp = "make-rc"]
            pub fn new(value: T) -> $name<T>;
            #[lisp = "make-rc"]
            pub fn pin(value: T) -> Pin<$name<T>>;
            #[lisp = "rc-try-unwrap"]
            pub fn try_unwrap(this: $name<T>) -> Result<T, $name<T>>;
            #[lisp = "rc-new-cyclic"]
            pub fn new_cyclic<F: FnOnce(&$half<T>) -> T>(make: F) -> $name<T>;
            #[lisp = "rc-into-inner"]
            pub fn into_inner(this: $name<T>) -> Option<T>;
        }

        impl<T: ?Sized> $name<T> {
            #[lisp = "rc-cell-strong"]
            pub fn strong_count(this: &$name<T>) -> usize;
            #[lisp = "rc-cell-weak"]
            pub fn weak_count(this: &$name<T>) -> usize;
            pub fn ptr_eq(this: &$name<T>, other: &$name<T>) -> bool;
            pub fn as_ptr(this: &$name<T>) -> *const T;
            // (which is to the place in the one that holds it, and so says which that is)
            pub fn into_raw(this: $name<T>) -> *const T;
            #[lisp = "rc-of-pointer"]
            pub unsafe fn from_raw(pointer: *const T) -> $name<T>;
            #[lisp = "rc-downgrade"]
            pub fn downgrade(this: &$name<T>) -> $half<T>;
            pub fn get_mut(this: &mut $name<T>) -> Option<&mut T>;
        }

        impl<T> $name<T> {
            pub unsafe fn increment_strong_count(pointer: *const T) {
                let held = $name::from_raw(pointer);
                mem::forget(held.clone());
                mem::forget(held);
            }
            pub unsafe fn decrement_strong_count(pointer: *const T) {
                drop($name::from_raw(pointer));
            }
        }

        impl<T: Clone> $name<T> {
            pub fn make_mut(this: &mut $name<T>) -> &mut T;
            pub fn unwrap_or_clone(this: $name<T>) -> T;
        }

        impl<T> $half<T> {
            #[lisp = "make-weak-ref"]
            pub fn new() -> $half<T>;
        }

        impl<T: ?Sized> $half<T> {
            #[lisp = "weak-upgrade"]
            pub fn upgrade(&self) -> Option<$name<T>>;
            #[lisp = "weak-strong-count"]
            pub fn strong_count(&self) -> usize;
            #[lisp = "weak-weak-count"]
            pub fn weak_count(&self) -> usize;
            #[lisp = "weak-ptr-eq"]
            pub fn ptr_eq(&self, other: &$half<T>) -> bool;
        }
    };
}

// A cell that is filled once, and what is made when it is first looked at.
macro_rules! filled_once {
    ($name:ident) => {
        impl<T> $name<T> {
            #[lisp = "make-once-cell"]
            pub fn new() -> $name<T>;
            #[lisp = "once-get"]
            pub fn get(&self) -> Option<&T>;
            pub fn get_mut(&mut self) -> Option<&mut T>;
            #[lisp = "once-set"]
            pub fn set(&self, value: T) -> Result<(), T>;
            #[lisp = "once-get-or-init"]
            pub fn get_or_init<F: FnOnce() -> T>(&self, make: F) -> &T;
            #[lisp = "once-take"]
            pub fn take(&mut self) -> Option<T>;
            #[lisp = "once-take"]
            pub fn into_inner(self) -> Option<T>;
        }
    };
}
macro_rules! made_when_looked_at {
    ($name:ident) => {
        impl<T> $name<T> {
            // (the closure is its own from here on, to call and to drop)
            #[keeps]
            pub fn new<F: FnOnce() -> T>(make: F) -> $name<T>;
            #[lisp = "lazy-value"]
            pub fn force(this: &$name<T>) -> &T;
        }
    };
}

// What holds one value is made From it.
macro_rules! holding {
    ($($holder:ident),+) => {$(
        impl<T> From<T> for $holder<T> {}
    )+};
}

// LEFT and RIGHT have each of TRAITS for the other. Each of these is an
// impl that the library has for the two types exactly as they are written:
// `String == &str` is one, and `&String == str` is not.
macro_rules! either_way {
    ($($trait:ident),+; $left:ty, $right:ty) => {
        $(
            impl $trait<$right> for $left {}
            impl $trait<$left> for $right {}
        )+
    };
}

// ------------------------------------------------------------------
// The modules

// What Rust has in a module and this library has not, each by its name and
// the kind of thing that it is: `unsupported! { trait Binary, Octal; fn
// format; }`. A type is a `type`, whether Rust makes a struct, an enum or
// an alias of it.
macro_rules! unsupported {
    () => {};
    (trait $($name:ident),+; $($rest:tt)*) => {
        $(#[unsupported] pub trait $name {})+
        unsupported!($($rest)*);
    };
    (type $($name:ident),+; $($rest:tt)*) => {
        $(#[unsupported] pub struct $name;)+
        unsupported!($($rest)*);
    };
    (fn $($name:ident),+; $($rest:tt)*) => {
        $(#[unsupported] pub fn $name();)+
        unsupported!($($rest)*);
    };
    (const $($name:ident),+; $($rest:tt)*) => {
        $(#[unsupported] pub const $name: ();)+
        unsupported!($($rest)*);
    };
    (mod $($name:ident),+; $($rest:tt)*) => {
        $(#[unsupported] pub mod $name {})+
        unsupported!($($rest)*);
    };
}

#[core] pub mod any;
#[core] pub mod array;
#[core] pub mod ascii;
#[core] #[alloc] pub mod borrow;
#[alloc] pub mod boxed;
#[core] pub mod cell;
#[core] pub mod char;
#[core] pub mod clone;
#[core] pub mod cmp;
#[alloc] pub mod collections;
#[core] pub mod convert;
#[core] pub mod default;
pub mod env;
#[core] pub mod error;
#[core] pub mod f32;
#[core] pub mod f64;
#[core] #[alloc] pub mod ffi;
#[core] #[alloc] pub mod fmt;
pub mod fs;
#[core] pub mod future;
#[core] pub mod hash;
#[core] pub mod hint;
pub mod io;
#[core] pub mod iter;
#[core] pub mod marker;
#[core] pub mod mem;
#[core] pub mod num;
#[core] pub mod ops;
#[core] pub mod net;
#[core] pub mod option;
pub mod os;
#[core] pub mod panic;
pub mod path;
#[core] pub mod pin;
#[core] pub mod prelude;
#[core] pub mod primitive;
#[core] pub mod ptr;
pub mod process;
#[alloc] pub mod rc;
#[core] pub mod result;
#[core] #[alloc] pub mod slice;
#[core] #[alloc] pub mod str;
#[alloc] pub mod string;
#[core] #[alloc] pub mod sync;
#[core] #[alloc] pub mod task;
pub mod thread;
#[core] pub mod time;
#[alloc] pub mod vec;

// The modules that Rust has beside these, and that are not made here.
#[core] #[alloc] #[unsupported] pub mod alloc {}
#[core] #[unsupported] pub mod arch {}
#[core] #[unsupported] pub mod assert_matches {}
#[unsupported] pub mod backtrace {}
#[core] #[unsupported] pub mod range {}

// The modules that have the names of the whole numbers' types. What a type
// has of its own is with the type; these are its least and its greatest by
// the module's name, as they were first written.
macro_rules! number_modules {
    ($($number:ident),*) => {
        $(
            #[core]
            pub mod $number {
                pub const MIN: $number;
                pub const MAX: $number;
            }
        )*
    };
}
number_modules!(i8, i16, i32, i64, i128, isize, u8, u16, u32, u64, u128, usize);
