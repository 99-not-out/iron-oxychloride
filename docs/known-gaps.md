# Known gaps

What clrust does not do, does differently from rustc, or takes where rustc
refuses. Rust's guarantees stop at what this version implements, so this
page is the other half of every claim that the rest of the documentation
makes.

It is sorted by subject. Each [reference page](reference/README.md) ends
with what is left out of its own subject, and those lists are not repeated
here: [moves](reference/moves.md) and [borrows](reference/borrows.md) say
what the checker lets through, [threads](reference/threads.md) what of
`Send` and `Sync` is not checked, and so on. The two
[conformance scores](conformance.md) show what stops other people's
programs, which is the most honest list of all.

- [The language](#the-language)
- [Generics and traits](#generics-and-traits)
- [Patterns](#patterns)
- [Moves, borrows and drops](#moves-borrows-and-drops)
- [Macros](#macros)
- [Modules, tests and `#[cfg]`](#modules-tests-and-cfg)
- [The standard library](#the-standard-library)
- [Files, streams and the environment](#files-streams-and-the-environment)
- [Errors and messages](#errors-and-messages)
- [From Lisp](#from-lisp)

## The language

- **Of `unsafe` Rust there are no unions, no functions of C's and no memory that
  a program allocates itself.** [Raw pointers](reference/pointers.md)
  are there, and each is a place and not an address: what is undefined in Rust
  is a panic, and a few things that Rust defines are one as well.
- **`async` is there, and tokio is not**, which stands on the system's own calls.
  A few things about futures are taken that rustc
  refuses: one that took an `Rc`, or holds one across an `.await`, where it has to
  be `Send`;
  a `Pin::new` of what is not `Unpin` (E0277), and what is written to through the
  `Pin` of it; an `async fn` that waits for itself without a `Box` (E0733); and
  of what an `.await` gives, that it is used after what the future was lent has
  been changed (E0502). An `impl AsyncFn()` is not given a closure that returns a
  future of another kind than an `async` block. [What is left
  out](reference/async.md#what-is-left-out) has the list.
- **A `const { .. }` block is run where it stands**, each time that the program
  gets there, and not once when it is compiled. What it gives is the same. But
  `const { assert!(..) }` that fails is a panic when it runs, where rustc
  refuses the program (E0080).
- **A few things are taken that rustc refuses.** `let x = y.into();` compiles
  where nothing says what `x` is to be: it is what `y` is. (So a `bool` that a
  closure turns `into()` a number, with nothing to say which number, stays a
  `bool`, and `flags.into_iter().map(|f| f.into()).sum::<u32>()` is refused
  for that, E0277, and not because nothing says, E0283.) A method is called on
  a number that nothing gave a type to, `2.pow(2)`, which is an `i32` then. A
  method of a trait is called without the `use` of the trait, where no trait
  that is in scope has one of that name: `v.write_all(b"ahoy")` of a
  `Vec<u8>`. So `v.split(10)` of one is the `split` of `BufRead`, where rustc
  wants the closure of a slice's. `catch_unwind` takes any closure, whether or
  not it is `UnwindSafe`, and any type is taken for a `T: UnwindSafe`:
  `AssertUnwindSafe(f)` is `f`. (What a panic was raised with comes back as
  the `Box<dyn Any + Send>` that it is in Rust. One thing in it differs: rustc
  writes a literal that is an argument into the text, so `panic!("berth {}",
  7)` is raised with a `&'static str` there, and with a `String` here.) And a
  function can have the name of something that a `use` brings in beside it:
  the name is then the function's. A crate that is `#![no_std]` can name `std`
  all the same. Two impls of one trait that both fit a type (E0119) are both
  taken, and which of them is called is not promised; a trait that one type
  derives twice is taken as well. And a `&mut` that is in a variable can be
  handed on by a plain `let` twice, `let a = x; let b = x;`: it is lent each
  time, as it is to a call, where rustc has moved it (E0382). So it is when it is
  given twice to a generic function, `f(r); f(r)` of an `fn f<T>(what: T)`.
- **A method takes `self`, a reference to it, or a `Box`, an `Rc` or an `Arc`
  of it**, and that by reference as well: `self: Rc<Self>`, `self: &Arc<Self>`.
  So is `self: Pin<&mut Self>`, and a `Pin` of any of those. A box in a box is
  not, `self: Box<Rc<Self>>`.
- **A number that does not fit its type is refused as rustc's lint refuses
  it**, ``literal out of range for `u8` ``, and let through by
  `#[allow(overflowing_literals)]` as it is there. One such number is said
  for each function, where rustc says them all. And it is not looked for in
  the number that a variant is given, `Big = 300` under `#[repr(u8)]`, nor
  in a number that is cast where the length of an array is written,
  `[0u8; 300 as u8 as usize]`.
- **A file is tidied as it is read, and other text is not.** A byte order
  mark, `\r\n` at the ends of lines and a `#!` first line are dealt with
  where a file is read. Text that is handed over as a string, to `rust:eval`
  or at the prompt, is taken as it is: a string literal that goes over the
  end of such a line keeps the `\r`. And a carriage return by itself inside
  a string literal, which rustc refuses, is accepted. A file that is not
  UTF-8 is turned down with rustc's first line, ``couldn't read `menu.rs`:
  stream did not contain valid UTF-8``, and not with the line, the column
  and the byte that rustc goes on to give.
- **One function of hundreds of statements is slow to compile, and a longer
  one is not compiled at all.** The work that SBCL's compiler does on a
  function grows much faster than the function does. With an `if` after each,
  50 `let`s in one function take 0.4 seconds to compile, 100 take 2.3 and
  200 take 21; with 400 the compiler runs out of memory, and says so in
  Lisp's words. A build with `--release` takes about half as long. It is the
  number of statements in the one function that counts, and not how they are
  nested or what they declare. Nothing is done about it, because functions
  are not that long: of some 214,000 functions in 577 crates of crates.io,
  one in a thousand has 80 statements or more, and none has more than 61
  `let`s in scope at one place. Thirteen have between 200 and 367 statements,
  and the only ones past that are in one crate's tests of its own macros.

## Generics and traits

- **What something generic moves is checked when it is used.** rustc checks
  the body of a generic function once, against its bounds. So does clrust
  for its types:
  [what a body asks of a type parameter](reference/generics.md#the-body-is-checked-where-it-is-written)
  that no bound promises is refused where it is written, used or not. But
  what it moves and borrows is checked of each function that is made from
  it, with the types that one is for. So
  `fn twice<T>(x: T) -> (T, T) { (x, x) }` is accepted while nothing uses
  it, and while what it is used with is `Copy`, where rustc refuses it as it
  stands (E0382). Used with a `String` it is refused here too, and the error
  names the function it was found in, `twice::<String>`. So it is with a
  method that a trait provides, and with what clrust cannot carry out for
  one set of types.
- **A bound is checked at each use, against one table of impls.** The library's
  impls are declared in that table, beside the program's own and those that a
  `#[derive]` writes, and [a check of the
  suite](contributing.md#the-test-suite) holds it to rustc's answer for more
  than 120,000 pairs of a type and a bound of the library's. A bound that is not
  met is rustc's E0277, with its first line and at its place. Iterators and
  closures are outside the table: a parameter that is bounded by `Iterator`,
  `IntoIterator` or one of the `Fn` traits [stands for the iterator or the
  closure](reference/generics.md), and what is handed over for it and is
  neither is `mismatched types`, in clrust's words. Every iterator is taken to
  be `Clone` and `Debug`, and a closure to be what a `fn` pointer is: so a
  closure is shown with `{:?}`, and two closures or two functions are compared
  with `==`, where rustc refuses. Whether a type has a size is asked of the
  type parameters of an impl, so `impl<T: Shape> Shape for Box<T>` is not for a
  `Box<dyn Shape>`, and not of a function's: a `fn area<T: Shape>(shape: &T)`
  takes a `&dyn Shape`, where rustc wants `T: ?Sized`. `Send` and `Sync` are
  [not asked in a bound](reference/threads.md), and a `dyn` type does not keep
  them: a `Box<dyn Error + Send + Sync>` is a `Box<dyn Error>`, is written so
  in a message, and is turned `into()` one, which rustc refuses. A bound
  written on a struct itself, `struct Wrapper<T: Display>`, is not asked where
  a `Wrapper` is made or named. And a tuple has the library's impls up to
  twelve long, as in Rust, but is `Clone` and `Copy` only up to sixteen, where
  Rust has those two for a tuple of any length.
- **An `impl Into<Label>` in a parameter is converted where the function is
  called,** before its body begins, and not where the body says `.into()`:
  it shows where the conversion prints, or the body returns before it. A
  type parameter is converted where the body says, as in Rust:
  `fn tagged<L: Into<Label>>(label: L)`.
- **Where the library puts values in order, it asks `Ord::cmp`.** `sort`,
  `sort_by_key`, `min`, `max`, `max_by_key`, `clamp`, a `BinaryHeap` and
  `collect` into a `BTreeSet` call the `cmp` of the type, as `binary_search`
  and a `BTreeMap` do in Rust as well. rustc's library asks `lt` in those
  places, which is `partial_cmp`. The two are one order in any type that Rust
  calls right. A type whose `PartialOrd` and `Ord` disagree is sorted by its
  `cmp` here and by its `partial_cmp` under rustc.
- **What a program's impl writes again of a method that the library
  provides is what a call of the method runs,** but not always what the
  library itself asks. Where an impl of
  `PartialEq` writes an `ne` of its own, or one of `PartialOrd` an `lt`, the
  `!=` or the `<` between two such values calls it, as the method called by
  its name does. Inside a `Vec`, an array, a slice or a tuple it is `eq`
  that is asked of what is held, where rustc's library asks `ne`: of what a
  `Vec`, an array or a slice holds even for `==`, and of what a tuple holds
  for `!=`. The two differ for a type whose `ne` is not the opposite of its
  `eq`.
- **What an `impl Trait` in a function's result hides is known only of a
  value.** It is [a trait object](reference/traits.md#what-impl-trait-gives-back)
  here, and what no value is asked for is refused by name: `S::made()` and
  `S::LIMIT` where `S` turns out to be one. So is a method with type parameters
  that the trait does not provide a body for; one that it does provide, where
  the type behind the `impl` has written it again and the two would have to be
  told apart; and `-> impl Source` that does not say its `Item`, where that is
  asked for. The type itself in place of the `impl` settles each of them.
- **A `dyn` type that cannot be is refused wherever it is written,** an alias
  that nothing uses included, `type Any = dyn Clone;`. rustc says so where the
  alias is used.
- **Of an associated type with parameters** most is here ([the
  page](reference/traits.md#an-associated-type-with-parameters)). A `const`
  among its parameters, `type Row<const N: usize>`, is refused, and so are a
  bound that says what it is for one type, `F: Shelf<Of<u8> = Vec<u8>>`, and a
  `where` about what it gives for a type of its own: each is `not supported
  yet`. What the trait asks of the parameter, `type Of<T: Clone>`, is not asked
  of what is given for it where the type is written.
- **Types that are numbers** are worked out as far as an impl that asks the same
  trait of a smaller type. One that asks it of a larger type each time, `impl<T,
  N> Shl<Next<N>> for Next<T> where Next<Next<T>>: Shl<N>`, can be declared. To
  use it is refused, `reached the recursion limit` or `the compiler ran out of
  stack`, where rustc comes to the end of it; and a crate with many of those,
  `typenum` for one, is not compiled.
- **Lifetime parameters are parsed and ignored,** and so is `for<'a>` in a
  bound, and the `use<..>` of an `impl Trait`.
- **An iterator has one type here, whatever made it.** A function that gives
  back an `impl IntoIterator<Item = impl IntoIterator<Item = u8>>` cannot give a
  `Vec` of `Vec`s: that is `mismatched types`. A function that takes an `I:
  Iterator` and returns a struct over it, `fn pairs<I: Iterator>(from: I) ->
  Pairs<I>`, returns a `Pairs` of [the one type that iterators
  have](reference/generics.md#over-any-iterator): `let few: Pairs<Range<i32>> =
  pairs(1..4);` is `mismatched types`, and without the type it runs.
- **A length, and what a const parameter is given, are worked out only so
  far**: literals, constants, those that a trait gives a type among them
  (`[u8; <u64 as Written>::ROOM]`), arithmetic, comparisons, `if`, how long a
  constant array or text is, and most functions of the library's that go
  from numbers to a number, `2_u64.pow(63)`, `size_of::<u32>()`. A `const fn`
  of the program's in one, `[0u8; slots()]`, is refused, `array lengths must
  be integer constants`; and so are the library's that are written in Rust
  here (`div_ceil`, `next_multiple_of`, `next_power_of_two`), what goes by way
  of an `Option` or an array (`checked_sub(3).unwrap()`, `from_be_bytes`), an
  element of a constant array, `[0u8; SIZES[1]]`, and a `match`. In the value
  of a constant that no type depends on all of them may stand. The other way
  about, `[0u8; 1_usize.max(3)]` is taken, where `max` is not `const` in Rust, and so is
  `[u8; Self::SIZE]` in an impl with parameters.
- **The number that a variant is given is worked out as far as that**, from
  literals, constants, arithmetic and the library: `Ebb = 1 << 4`. A `const fn`
  of the program's in one is refused, and so is another variant's number, `Flow
  = Tide::Ebb as isize + 1`. The number of a variant that has fields is what
  such variants are compared and hashed by, and is not in the value: to read it
  through a pointer, `*(self as *const Self as *const u8)`, is a panic.
- **A struct of yours loses sight of what it holds in a `Box` or behind a `&`
  alone.** There a `Box<Lid<Slate>>` is taken for a `Box<Lid<dyn Shape>>`, where
  `Lid` is a `struct Lid<T: ?Sized>(T)`. Behind a `&mut`, in an `Rc` and in an
  `Arc` that is refused, and says so. Where `Lid` has no `?Sized`, or has its T
  in two fields, rustc refuses what is let through here. Of the library's types
  a `Box`, an `Rc`, an `Arc`, a `Weak`, and a `RefCell`, a `Mutex` or an
  `RwLock` in one of those do as they do in Rust. And of the statics only a struct, an array or a
  tuple may [lead back to
  itself](compiler-guide.md#statics-that-lead-to-each-other): an enum that
  does is refused.
- **Traits stop short, too.** A trait of yours can be implemented for `&T`,
  for `&mut T` and [for
  closures](reference/traits.md#what-a-program-can-implement), and an operator
  or a comparison of the library's, `Default` and `IntoIterator` for the two
  references: `impl Add for &Grid` is what `&a + &b` calls, and `Grid + Grid`
  is then another impl's. A comparison for a `&mut` to an enum or to a number is
  what `==` between the two calls, and not what one of two `Vec`s that hold them
  does. `From` can be for a `&T` as well. No other trait of
  the library's can be: not `Iterator`, `Extend` or `Write`. One that has no
  functions, a mark, can be
  implemented for a type of the library's iterators, `impl<T> Trivial for
  std::slice::Iter<'_, T> {}`, and every iterator has the mark then, since
  they are one type; one that has functions cannot, `impl<I: Iterator> Skips
  for Peekable<I>`. `dyn Shape` and
  `dyn Shape + Send` are [one
  type](reference/traits.md#what-an-objects-type-implements), so that an impl for each is taken only where the two say the same. An `impl
  Shape for Box<T>` is called for what is known to be a `Box`, `boxed.area()`,
  and where the box is made a `dyn Shape`, and not where it is handed to
  `Shape::area(&boxed)`: a `Box` is the value that it holds, and it is what
  `T` implements that is found there. So that is taken as well, and `&boxed`
  as a `&dyn Shape`, where only `Slate` is a `Shape` and no `Box<Slate>` is,
  which rustc refuses. (A bound is held to it: `Box<Slate>` is not handed over
  for a `T: Shape`.) Of an `Rc<RefCell<dyn Trait>>`, and of an `Arc` of a
  `Mutex` or an `RwLock`, what is in the cell has to be a struct: a number, a
  tuple or an enum there is refused by name, and so is a `#[repr(transparent)]`
  struct of a number, which is that number. So it is with a `Weak<dyn
  Trait>`. An object of a trait of yours that has
  `Iterator` above it, `Box<dyn Queue>`, is gone through by its `next`: a
  method that `Iterator` provides and the type has written again, an `nth` of
  its own, is not called through the object. Where a value [derefs
  to](reference/traits.md#a-deref-of-the-programs) a `dyn FnMut` and is
  called, it is its `deref` that is, and not its `deref_mut`. Of [a function
  that is named by a path](reference/traits.md#by-a-path), two things differ.
  `f64::from` is not handed on in a program that has an `impl From` for `f64`
  of its own, and `.map(<T as Into<f64>>::into)` is not there. What a `fmt`
  had written before it failed is not kept, as it is by rustc's `write!` to a
  `String`. A program's own `impl RangeBounds` is for its own calls: `drain`
  and `range` do not take it. A trait with a method that asks more of `Self`
  in a `where` of its own, `where Self: Laden`, can be made a trait object,
  which rustc refuses (E0038).
- **`#[derive]` writes the impl that it names, with the bounds that rustc
  gives it**, so a type that does not derive `Debug`, `Clone` or `PartialEq`
  is not shown, cloned or compared. Some mistakes with one are said
  differently. A `#[derive]` on a variant, a field or a `let` is ignored,
  where rustc refuses it. Where the path of a derive is wrong,
  `#[derive(std::nothing::Debug)]`, the E0433 names the last part of it,
  and rustc's the first part that is not found. Where a derived `PartialOrd`
  is over a field of a type made of one that cannot be compared, a
  `Vec<Flint>`, rustc says so of the `Vec` and of the `Flint`, and clrust of
  the `Flint`. A `#[derive(Copy)]` of a type that is not `Clone` is said
  (E0277) beside an `impl Copy` that is refused for a field of another type
  (E0204), where rustc then says the second alone; and that E0204 does not
  point at the field. Under each of these rustc points at the name in the
  `#[derive]`, and clrust notes which derive it was.

## Patterns

- **Whether patterns cover every case is checked as rustc checks it**, and
  said in its words: E0004 of a `match`, E0005 of a `let`, a parameter or a
  `for`. Where the check cannot be sure, it says nothing, and the `match` is
  compiled with a last arm that panics. It is not sure of a constant whose
  value it cannot read where the constant is declared: one that is made by a
  call, an `if` or a comparison, or of floats. It does not look at a body in
  which the types were wrong in some other way. And where what is matched is
  written `*r` or `r.field`,
  rustc asks for an arm even of a type that has no values, and clrust does
  not.
- **Some patterns are taken that rustc refuses:** a string literal against a
  `String`, a slice pattern against a `Vec`, a variant against a `Box` of the
  enum, a constant against a reference to its type, and a constant of a type
  that has no `PartialEq` and `Eq`.
- **In what is said of a case that is left out**, a struct of the library's
  whose fields are not known here is written `_`. After a name that one
  alternative binds and another does not (E0408), the borrows of that body
  are not checked.
- **Not read as patterns:** `&&mut depth`, which is taken for
  `&&(mut depth)` and then does not fit; and an end of a range that is named
  through a trait, `0..=<Deck as Limit>::TOP`.

## Moves, borrows and drops

- **The borrow checker refuses only what it is sure of.**
  [Moves are checked](reference/moves.md), and so is mutability
  (`let` versus `let mut`, `&` versus `&mut`), and so is
  [what is lent](reference/borrows.md): that page says what is
  left out. Nothing at run time depends on any of it: a reference that
  outlived its variable would keep the value alive. Only
  [a `RefCell` counts its borrows](reference/refcell.md) as the
  program runs. Threads are where it matters: what is checked of
  [what a thread is given](reference/threads.md) is all that keeps two of
  them from changing one thing at once, and in the cases which that page
  lists as let through, two can.
- **Dropping stops short of iterators.** An iterator that owns what it gives
  out (`v.into_iter()`, `drain(..)`) and is left before its end does not drop
  the rest, though a `for` over a `Vec` does. An adaptor that throws items
  away (`filter`, `skip`, `step_by`, `count`, `last`, `nth`) does not drop
  them, nor does `into_keys` drop the values. A closure that owns something
  and is handed to a lazy adaptor such as `map`, or to a method that looks
  through text with it, such as `find`, is never dropped. An iterator of
  the program's own that has an `impl Drop` is dropped at the end of a `for`
  over it, and not by a method that uses it up: `sum`, `find`,
  `take(2).collect()`. Nor are the
  items of an iterator that was cloned, where they are not `Copy`: see
  [the clone of an iterator](#the-standard-library) below.
- **And of a few other things.** An `impl Drop` for an enum that has a variant
  without fields is refused: such a variant is a Lisp keyword, which does not
  know what enum it belongs to. A closure that moves a field out from behind a
  `Box` takes the whole `Box`, and `let _ = x;` in a `move` closure still
  takes `x`. An `FnOnce` that is called as anything but a variable or a field,
  the result of another call for one, is dropped at the end of its statement
  or with its owner. A clone or a copy of a closure that owns nothing shares
  the variables it took by value with the original, which shows only if it
  changes them. A `map.entry(key)` that is never used does not drop its key,
  and one that is removed, `occupied.remove()`, or given another value, drops
  the value alone. Variables of the `rust>` prompt are never dropped. And what
  was compiled before a crate had its first `Rc`, `impl Drop` or borrow of a
  `RefCell`, at the prompt or by an earlier `rust:rust`, drops nothing until
  it is compiled again. What was to be put in a place is not dropped when the
  place is not to be had: the new value of `v[9] = value` where the index is
  out of range, and of `*cell.borrow_mut() = value` where the cell is lent.
  Nor is an error dropped by the `unwrap` or the `expect` that panics with it,
  nor a constant that is only looked into, `LIMIT.0`. A `Copy` type that
  writes its own `clone` has it called by `[mark; 2]` and by `copied()`, where
  Rust copies.

## Macros

- **A macro that is written in Lisp is called where an expression is, and
  returns one.** It cannot make an item: one that it returns is refused,
  as a tree with `stands where an expression is to be` and as text with
  ``expected expression, found keyword `fn` ``. An item that is written in
  its argument is found where the call is inside a function, and not among
  the statements of the prompt. Items are made from Lisp by a `defmacro`
  around `rust:rust`, as `examples/macros.lisp` does. And such a macro that
  writes a call of itself without end is not stopped as a `macro_rules!`
  one is, by the recursion limit: it ends as an internal error, `the
  compiler ran out of stack`.
- **Not every `use` brings a [macro](reference/macros.md).** One that a `use`
  names is brought, `use util::helper;`, and one that is called by its path is
  found; but `use util::*;` brings no macro of the program's, and a macro of
  the library's is named with its crate, `use std::vec as list;`, where rustc
  takes `use vec as list;` too. `include!` is read where an expression, an
  item or a statement is, and not as a pattern or a type; what is wrong with
  the types of an expression that it brings in is pointed at the `include!`,
  and not in the file. What a [procedural
  macro](reference/procedural-macros.md#what-is-different) is told and does is
  rustc's but for three small things. What a macro
  matches as a fragment has to be Rust that clrust reads, so syntax that is
  missing here is missing in a call's arguments too, unless it is only passed
  on as `tt`. Where a call is wrong rustc sometimes reads on and says more, or
  says it of another token: clrust says the first thing that is wrong, in
  rustc's words where it has them. Where rustc lists what could have come at a
  place, `expected one of` and six tokens, clrust names one. Where what a
  macro wrote stops short, rustc says that the expansion `ends with an
  incomplete expression`: clrust says so where an expression or the path of a
  macro was cut short, and elsewhere says what it expected and that the
  expansion ended. Of a name where an item was to begin clrust has rustc's
  words. Of some other words there, `unsafe` or `default` before a name, a
  keyword in the wrong case, rustc has more to say than clrust's `expected an
  item`, and a macro that is called there by a longer path is refused as such
  a path is anywhere: so is one whose name a macro matched with types, or as a
  longer path. Among items, after a visibility that no item follows, rustc
  goes on to say that what comes next is no item, or is left unread: clrust
  says the visibility. What rustc says as it reads what a rule might match as
  an `item`, of a `pub` on a macro in it, is said by clrust only where that
  rule is the one that fits. Where statements are, a call in braces after a
  `pub` is an expression to rustc, and here the statement that it would be
  without the `pub`; and attributes in front of a `$reach:vis` that matched
  nothing are an item's here, where rustc takes an expression too. A pattern
  in which a repetition of nothing can be gone round without end keeps rustc
  matching until it is stopped: clrust refuses the call. `vec!`, `assert_eq!`,
  `dbg!` and `matches!` are `macro_rules!` macros in rustc's library, which
  say `no rules expected` of what they cannot take: here they say that an
  expression was expected. `$$` and `${...}` in what a rule writes, which
  rustc keeps for later, are tokens like any others here. What is wrong with
  the types of what a macro wrote is pointed at where rustc points, unless the
  macro is in another file or an earlier line of the prompt: then it is
  pointed at the call, or at the caller's token where rustc would point at a
  `$name` in the other file. Types that do not fit, or a move, at a token that
  two functions handed on to the same `$name` are one mistake here: rustc says
  it of each function, where it has anything more to show of each. An exported
  macro that another macro writes, or that is in the file of a `mod name;`
  which a macro writes, is known only below the call that writes it. The
  standard library's own macros count nothing towards the depth that
  `#![recursion_limit]` limits. A macro that is defined at the prompt sees the
  prompt's variables as they are when it is called. What a failed `assert!`
  says of its condition is broken into lines as rustc breaks it, but for a
  line that is too long inside a pattern, which is left whole.
  `rust:macroexpand` leaves the calls inside what it shows as they are, as
  Lisp's does, and the printer does not break a long line.

## Crates

- **A crate that is partly C is refused**, and so is one that is linked to a
  library of the system's: clrust links nothing. Any other [build
  script](reference/crates.md#build-scripts) is run. One that goes by the
  version of rustc alone is told 1.100.1, and may turn on what clrust has not
  got.
- **[Crates](reference/crates.md) are not fetched.** `cargo fetch` or `cargo
  vendor` gets them, and one from a git repository is not looked for.
- **[What is kept of them](reference/crates.md#what-is-kept-between-runs) is
  kept for one package**, and not shared by two that need the same. A Lisp that
  is running, and so Emacs, cannot use it: it compiles them once in each
  session, and again after another package was compiled that has the same crates
  with other features. [Crates that are given by their
  `path`](reference/crates.md#what-is-kept-between-runs) are kept together: an
  edit of one has all of them compiled again.
- **Where there is no `Cargo.lock`, a choice of versions is not gone back
  on.** If one crate wants `=1.2.0` of another and a second one `1.2`, which
  are asked for in the wrong order, both versions are taken where cargo would
  settle for the first.
- **A few things are let through.** Of two programs of which one lacks the
  features that it requires, the other is run, where cargo asks which. A `pub
  use` of a macro that is not exported is E0364 in rustc.
- **Every crate is read as Rust 2021**, but that `$x:pat` is what it is in the
  crate's own edition, and that a path of a crate of 2015 starts at its root.

## Modules, tests and `#[cfg]`

- **[Modules](reference/modules.md) stop at the function.** What a block
  declares, a function or a constant, a struct or a trait, is known in that
  block alone, as in Rust; Lisp knows it by its name and what it is declared
  in, `HALF#PORT`. A module is the one thing that a function declares which is
  kept in the module around the function: two functions that each declare a
  `mod` of one name are refused here unless the two are declared alike, where
  rustc tells them apart. A function that is typed at the `rust>` prompt can
  declare items in its body; a block that is typed there by itself, or in a
  `let`, cannot. The file of a module, opened in Emacs, is compiled as a
  program of its own: `C-c C-c` on the `mod name;` line of the file that
  declares it compiles it as the module that it is, from what is on disk. A
  `pub use ... as` another name, and a `pub use` of a module, give Lisp no new
  symbol and no new package: Rust code can use the new path, and Lisp uses the
  old one. `lisp!` and the names of an `extern "Lisp"` block are read in the
  crate's package, whatever module they are written in.
- **[Tests](reference/tests.md) are run one after
  another**, in the thread that asked for them, where Rust starts a thread
  for each: `--test-threads` is taken and ignored, and no other option of
  Rust's test runner is known but `--exact`, `--ignored` and
  `--include-ignored`; one that is not known ends the run with 101, as it
  does Rust's. There are no benchmarks and no tests in doc comments.
  A `#[should_panic]` or an `#[ignore]` that is written wrongly is not said
  to be. The report does not say where a panic was.
- **`#[cfg]` is honoured [where it is usually
  written](reference/cfg.md),** and on a type parameter it is a syntax error.
  `#![cfg(...)]` at the top of a file is ignored. `rust:*cfg*` has the names
  listed [on the page about `#[cfg]`](reference/cfg.md) and no others: not
  `target_feature`. `cfg!(test)` is true at the `rust>` prompt and under
  `clrust eval`, as it is under `clrust test`: only a file that is run or
  built is compiled without its tests.

## The standard library

- **The standard library is a subset.** What there is of it is declared, in
  Rust, in [`src/library/std.rs`](../src/library/std.rs) and a file for each
  of its modules under `src/library/std/`: that is the list. Of the 1,535
  stable functions that Rust's library has on the types and in the modules
  that programs use most, 1,375 are there, nearly 90 in a hundred; and of the
  160 that are not, 61 are unsafe or about raw pointers. What is most missed of
  the rest: the `kind()` of a `ParseIntError`, `char::decode_utf16`,
  `OsStr::display`, and `as_chunks_mut` and `as_rchunks_mut`, since an array
  that is in a row is a value there and not a part of another row:
  `chunks_exact_mut(4)`, with a `try_into` of each to a `&mut [u8; 4]`, does
  what they do. A missing method is a compile error
  naming it. A `PhantomData<String>` is shown by `{:?}` as that, and by rustc
  with the whole path of the type, `PhantomData<alloc::string::String>`. A
  `dyn Any + Send` is written `dyn Any` in a message, and a panic hook is not
  told where the panic was: `PanicHookInfo::location` is not there.
  (`Location::caller` is. In a function that is `#[track_caller]` and is called
  through a `fn` pointer or an object, it gives the last place that was told,
  where rustc gives the function's own.) And
  `any::type_name` is rustc's word for word, but for what is one type here and
  several there: any iterator is an `impl Iterator<Item = u8>`, a closure and
  a function are a `fn(u8) -> u8`, `+ Send` is left out, and an item that is
  declared inside a method of a trait's impl has another path.
- **Every name of Rust's library is known, and some are only known by
  name.** A `use` of what Rust has nothing of is rustc's E0432, and so is any
  path that leads nowhere. Of what Rust has and clrust has not, some hundreds
  of names, the `use` is let through and what goes on to need it is refused,
  in clrust's own words: ``the standard library's `std::num::IntErrorKind` is not
  supported``. Of a few names the two do not say the same. [A check of the
  suite](contributing.md#the-test-suite) lists them. Five of the kinds of an
  `io::ErrorKind` that rustc keeps for its nightly build, such as
  `Uncategorized`, can be named here. And rustc lets a `use` name what is no
  item of a module: a macro (`use vec as list;`), a derive, an attribute, or a
  type of the language's (`use u8 as Byte;`), none of which clrust does.
- **A few of the library's impls are known and not carried out.** A bound that
  names one is met, and the program that uses one is refused in clrust's
  words: ``the conversion of a `i32` to a `LazyCell<i32>` is in Rust's library,
  and clrust does not carry it out yet``. A `LazyCell` and a `LazyLock` are not
  made `From` a value, and what one has made is read through it and not changed; nor is
  the type of what makes it ever written, `LazyLock<u8, fn() -> u8>`. The
  `args` and the `envs` of a `Command` take the library's own kinds of text,
  and not what a type of the program's lends by its `impl AsRef<OsStr>`, which
  `arg` does take. `{:?}` of a `thread::Builder` is let through, and shows
  what it is in Lisp. `()` is not extended, and a pair of collections is
  neither extended by pairs nor collected into: `unzip` makes one.
- **A [C string](compiler-guide.md#c-strings) has no address**, since there is
  no C to give it to: `as_ptr`, `into_raw` and `from_raw` are not there, nor
  is a `Cow<CStr>` made from one. A `FromBytesWithNulError` is no enum to be
  matched.
- **The other collections are simple inside.** A `VecDeque` and a `LinkedList`
  are vectors, as a `Vec` is: what is put at the front, or taken from it, moves
  everything behind it along by a place. A `BTreeMap` and a `BTreeSet` are a
  row kept in order: a key is found by halving the row, and one that goes in or
  comes out moves what is on the shorter side of it. So the answers are Rust's,
  and the order of everything that can be seen, but a queue of a million, or a
  map filled a key at a time in no order, costs more here than there. A
  `BinaryHeap` is a heap in a vector, as Rust's is. The variants of a
  `TryLockError` and of a `TrySendError` are not there to be matched.
- **A map is in the order that its keys were put in.** So it is with
  a hasher of the program's as well, where Rust's order is fixed by the numbers
  that the hasher makes, and is another: a program that prints such a map
  prints it differently. `RandomState` is the same in every run.
  [The numbers of `DefaultHasher` are rustc's](reference/hashmap.md#hashing),
  but for the few types of the
  library's whose hash is not written out: an `io::ErrorKind`, a `FileType`
  and an `Ordering` of the atomics, where they are clrust's own. (An `Instant`
  and a function have another
  number each time a program runs, under rustc as well.) And a map is asked
  for a key by what its type lends, a `&str` for a `String` or what an `impl
  Borrow` of the program's says. The `join` of a row goes by what the library's
  types lend alone: `[Name(..), Name(..)].join("-")`, beside `impl Borrow<str>
  for Name`, is refused.
- **A range is a value where it is kept, and only an iterator where it is gone
  through.** `let beds = 2..6;` is a `Range`, as it is in Rust: a struct with
  its `start` and `end`, that can be kept in a field or a `Vec`, compared,
  shown with `{:?}`, asked `contains`, `len` and `is_empty`, given as an index
  or to `drain`, and gone through, since it is an iterator besides. So are the
  other five kinds. A range that is written where it is gone through (`for i in
  0..n`, `(0..n).map(..)`, `zip(0..n)`, what a function hands back as an `impl
  Iterator`) is never made into a struct: it is counted through as it stands.
  And `len()` is there for a range of any integers, where rustc has it for the
  smaller ones alone.
- **Whether an iterator has a back, and knows its length, is found out as the
  program runs.** A range, the iterators of a `Vec`, `chars()`,
  `char_indices()`, `split()` and its kin, `lines()`, and what `map`, `filter`,
  `rev`, `enumerate`, `zip`, `chain`, `take`, `skip` and `step_by` make of
  those, and `flatten`, `flat_map` and `peekable`, can be taken from the back:
  `rev()`, `next_back()`, `nth_back()`, `rfind()`, `rfold()`, `rposition()`.
  `len()` is there where the count is certain. Asked of an iterator that has no
  back (`from_fn`, `take_while`, a `HashMap`'s) or does not know its length (a
  `filter`), these are a panic when the program runs, where rustc refuses to
  compile it. And `text.split(' ').enumerate().rev()`, which rustc refuses
  because a `Split` does not know its length, runs here.
- **An iterator and its clone fetch each item once.** Rust copies whatever
  makes the items, a closure and what it captured with the rest, and each of
  the two then makes its own. Here the two share what makes them, and what
  one has had is kept for the other: the same items, in the same order, for
  each. It shows where making an item does something else besides: a `map`
  that prints, prints once for an item and not twice. Where the items are not
  `Copy`, Rust clones those that are left when the iterator is cloned. Here
  each of the two is handed a clone of an item when it comes to it: so a
  `Clone` of yours is called for both, and later, and what they were cloned
  from is never dropped.
- **A closure of another shape than a method of the library's asks for is
  refused in clrust's words.** `text.find(|n: u8| n > 1)` is ``mismatched
  types: expected `fn(char) -> bool`, found `fn(u8) -> bool` ``, where rustc has
  E0631, and one of the wrong number of arguments is said so too (E0593).
- **`{:?}` shows an iterator only where it is made.** `println!("{:?}",
  depths.iter())` prints `Iter([1, 2, 3])`, as rustc does, and so do the
  iterators of the other collections, `chars()` and `bytes()`, where the call
  that makes one is itself what is printed. An iterator that is in a variable,
  or that `map` or another adaptor made, is refused when the program is
  compiled: every iterator is one type here, and cannot say which it is.
  Collect it, and print that. What the iterator of a `HashMap` or a `HashSet`
  shows is in the order that clrust keeps them in. (The `rust>` prompt shows
  the value of a line that is an iterator as `<iterator>`.) A closure is shown,
  as `<closure>`, where rustc has no `Debug` for one. And `{}` takes an
  iterator of `char`s, and shows the text.
- **What `format_args!` makes is text at once**, and `fmt::Arguments` has no
  `as_str`, which says whether there was anything to put in.
- Which characters `{:?}` shows by number, as it does `'\u{a0}'`, is asked of
  SBCL's Unicode tables. Those of SBCL 2.6.11 and rustc 1.100 give the same
  answer for every character; a character that is new to one of two other
  versions may be shown differently.
- `f.to_int_unchecked()` on a number that does not fit is undefined in Rust.
  Here it gives what rustc's code gives on the same kind of machine, ARM64 or
  x86-64, when that is not optimized: with `-O` rustc has other answers.

## Files, streams and the environment

- **Files and streams stop short of** `LineWriter`, `Read::chain`, what sets a
  file's permissions and times, and of `std::os` what is beyond [the numbers of
  what is open and the facts of a
  file](reference/files-and-streams.md#what-the-system-knows-of-a-file). A
  `TcpStream` and a `TcpListener` are not made from a number nor given up for
  one (`from_raw_fd`, `into_raw_fd`), nor is a `Stdio` made from one: a `File`
  is, and a `Stdio` from that. The time at which a file was made and the parts
  of a second of its times are there on macOS and on Linux, and nowhere else.
  The `ino()` of a `DirEntry` is asked for when it is wanted, and is 0 if the
  file is gone by then. Two readers of one pipe, the second a `try_clone()` of the first, can
  each have read ahead what the other was to have; two of one file on a disk
  cannot. A `BufReader` of a `&[u8]` does not give it back
  (`get_ref`, `get_mut`, `into_inner`), and a `Take` of one has no `get_mut`.
  In Rust a `VecDeque<u8>` is a reader and a writer, and here it is neither. A
  `File` cannot be put in another's place through a reference: `*file =
  File::open(..)?`, where `file` is a `&mut File`, is an error when it runs.
  `write!` gives a writer of your own its text in one piece, where Rust gives
  it part by part.
- **Of the network there is TCP.** `UdpSocket` is refused by name, and so are
  sockets that are files. [The page about it](reference/network.md#what-is-left-out)
  has what is left out of the addresses.
- **Nothing is held back in a buffer**, since a `BufWriter` is not flushed
  when it goes out of scope. It passes every write straight on, and a
  `BufReader` around a file, a Lisp stream or bytes reads nothing ahead:
  `{:?}` shows its buffer as `0/8192`, and `buffer()` and `capacity()` are not
  there.
  `BufWriter::into_inner` has nothing left to write, and gives a
  `Result<W, io::Error>`. A writer of the program's own gets the same bytes
  as under rustc, in other portions: `write!` hands it the whole text in one
  `write_all`, where rustc's makes a call for each piece of the format. Around a
  `TcpStream` it is felt: 104 bytes written in 12 pieces, and answered, take 126
  µs on one machine where rustc's take 77, and between two machines small
  writes may wait for one another.
- **An `OsString` that is not UTF-8 is kept, but the system is not given it.**
  `OsString::from_vec`, `as_bytes` and `env::var_os` have the bytes as they
  are. A file cannot be opened by such a name: on macOS there is none, and on
  Linux, where there can be, it is an `Err` here that says `Illegal byte
  sequence`. A program is not started with one among its arguments, and
  `set_var` does not take one. Where an argument of the program's own is not
  UTF-8, SBCL gives it no arguments at all, so `bin/clrust` starts its prompt.
  Where one of the variables is not, `env::vars` ends in an error, as
  `env::vars_os` does not under rustc. And two that are not UTF-8 are put in
  order by their characters, and not by their bytes. And `env::current_exe()` of
  a program that is run and was not built is SBCL.
- What the system's error numbers mean as `io::ErrorKind`s is checked against
  rustc on macOS and on Linux, number by number.

## On Linux, and with an older SBCL

- **A read into no bytes at all waits for nobody.** `stream.read(&mut [])` of a
  `TcpStream` gives 0 at once, as rustc's does on macOS. On Linux rustc's waits
  there until something has come.
- **A file that is no program**, because it does not begin with `#!`, is an
  error on Linux, as under rustc: `Exec format error`. Only where a `Command` has
  both a directory to start in and a name without a `/` is it given to `sh`.
- **The last digit of a sine** and the like is the C library's, here as under
  rustc. Two systems have different ones, and two processors with one system may
  as well.
- **On x86-64** clrust has been run on Linux, in a container that an ARM64
  machine emulates, and not on a processor of that kind. All but four of the 931
  checks of its suite passed. Those four are about a program that cannot be
  started and a division by nought that Lisp is told of, and there rustc's
  programs and SBCL by itself do the same.
- **With the SBCL of Debian 13, which is 2.5.2**, clrust builds, and 920 of the
  931 checks passed. The floats next to nought are printed with too many digits
  there (`4.9406564584124654e-324`, and not `5e-324`) and the smallest is read as
  0, a comparison with a NaN can be true, Lisp is not told of a division by
  nought, one of the test programs does not compile, and every thread has as much
  stack as the main one.

## Errors and messages

- A panic message has neither a `file:line:col` nor the number that rustc
  puts after the thread's name. The message text matches rustc's.
- **Where a program cannot be read, one mistake is said.** rustc often reads
  on past a mistake in a program's text and says the next one too. clrust
  stops at the first that is in the program's own text, and says it with
  what it had found wrong with macros and their calls before that, and with
  what it had said of a `pub` that stands where none is taken. Once a
  function has been read, the first thing that is wrong with its types or its
  names is said, for each function. What is moved or borrowed wrongly is all
  said. Where a file ends too soon clrust points at its end, and rustc at
  its last token. Brackets that do not match are a `mismatched closing
  delimiter` to rustc, which looks at them before anything else: here the
  bracket is one more token that was not expected.
- **A type that does not fit is said in clrust's own words**, with no number:
  `mismatched types`, where rustc has E0308. (It has rustc's number and place
  in a few cases: what is on the right of an operator or between the brackets
  of an index, and what a method of the library's that is called by its path is
  given to be called on, `Clone::clone(sloop)`.) Where it is what a method
  gives that does not fit, `let n: u8 = name.len();`, clrust points at the name
  of the method and rustc at where the whole expression begins; and of a tuple
  that is written out, rustc points at the part of it that does not fit, and
  clrust at the tuple. So is an assignment to what is not `mut` (E0384, E0596),
  a call with the wrong number of arguments (E0061), and a `for` over what is
  no iterator (E0277). A method that is not there is rustc's E0599 where it is
  certain that Rust has none: on a type of the program's own, on a type
  parameter that no bound gives it to, and for a name that a trait of the
  library's gives. On a type of the library's or a number it is ``no method
  named `display` found for type `&OsStr` ``, without the number, and a
  function that is looked for by such a type's path is ``cannot find function
  `Vec::from_parts` in this scope``: either is as likely to be missing here as to be a
  mistake, and [the scores](conformance.md) count them as gaps of the library.
  What is moved or borrowed wrongly has rustc's number and rustc's words. So
  has a bound that is not met (E0277, and E0271 where it is an associated type
  that differs), an operator that a type has not (E0369, E0368, E0600), an
  index that will not do (E0608, E0277), a `match` that leaves a case out
  (E0004), a `let` whose pattern can fail (E0005), and a name that a pattern
  binds twice or in one alternative only (E0415, E0416, E0408). Some of rustc's
  words are here without the number: `type annotations needed` (E0282), and a
  field that a struct literal names and the struct has not (E0560, and without
  the word `struct`). A cast that cannot be made is ``cannot cast `&str` as
  `u8` ``, whichever of its numbers and wordings rustc has for it. And a `use`
  that begins with `::` and names a module of the program is E0433 to rustc,
  and an unresolved import, E0432, here.
- **Of a bound that is not met, the first line is rustc's and the rest is
  shorter.** The tests hold the number of each such error, its line and
  column and its first line. Under that rustc has labels, notes and help,
  and clrust has the label and the notes that the trait itself gives. In a
  few shapes the first line or the count differs as well. A number that
  nothing gave a type is an `i32` by the time it is made a trait object, and
  is said to be one: `Box::new(5)` for a `Box<dyn Shape>` is
  `` `i32: Shape` `` here, and `` `{integer}: Shape` `` to rustc. A type is written
  as rustc writes it, but for the lifetimes that it was declared with (so
  what is missing of a `Lent<'a, T>` is said in clrust's words), the module
  that rustc adds where the library has a type of the same name
  (`galley::Duration`), the `'static` of a `dyn` type that a declaration
  names and of the `&'static str` that a literal is, and the place for an
  allocator in a `Vec<_, _>` whose items are not known. Where a type is
  found out only after the call that asks something of it, rustc names the
  whole type, `Option<_>: Clone`, and clrust the part that is the reason,
  `Flint: Clone`. Where a function is handed on that asks something of its
  type, `.map(Clone::clone)` over what is no `Clone`, rustc says so where
  the path is and twice more where the chain begins, and clrust where the
  path is. By its trait's path, a method
  of the iterators, `Iterator::count(5u8)`, is said not to be there, where
  rustc says that the type is no iterator (E0277). What an expression is after
  one of these errors is not known, so what rustc goes on to say of the result
  is not said; and in a function where a name was not found, a method that is
  not there is not said either.
- **A constant that cannot be worked out is a panic as the program starts**:
  `const PARTS: u32 = 10 / (2 - 2);` is `attempt to divide by zero` and an
  exit with 101, where rustc refuses to compile it (E0080).

## From Lisp

What Lisp does to a Rust value is checked only as far as its Lisp type
goes: Lisp can put a string in a `Vec<i32>`, and Rust will find out when it
uses the element. [What Rust cannot promise
here](lisp-interop.md#what-rust-cannot-promise-here) is the longer account.

- From Lisp, a `File` opened for both reading and writing has a trap that is
  SBCL's (2.6.11): straight after a read, the first `write-char`, `terpri` or
  `write-byte` on such an unbuffered stream is lost. `write-string` and
  `write-sequence` are not affected, and they are what Rust's own writes use.
- [An executable has no compiler in it](compiler-guide.md#executables), unless
  the program names it: a name of the package `RUST` in a `lisp!` or an
  `extern "Lisp"`. A name that is put together while the program runs, as by
  `(funcall (find-symbol "EVAL" "RUST") ...)`, is not seen, and there is no such
  function then.
- A function can be compiled again with another signature, and a struct
  with other fields: the compiler warns of both. What was compiled to call
  the function the old way panics until it is compiled again, and says
  so: `` `fn doubled() -> i32` was compiled to call `fn length() -> i32`,
  which is `fn length() -> String` now: it has to be compiled again ``. A
  struct's
  old values are obsolete, and what was compiled for them, its own methods
  and its trait methods and any function that takes one, still takes those
  and not the new ones: given a new one it is a Lisp type error, until it is
  compiled again. A file or a line whose definitions cannot all be made
  changes nothing. All of this is so where Rust is compiled as it is handed
  over: at the prompt, from Emacs, by `rust:eval`. A `(rust:rust "...")`
  form is compiled with the Lisp file that it is in, and there a struct
  cannot change its shape (`attempt to redefine the STRUCTURE-OBJECT
  class`), and what calls a function the old way fails with a Lisp type
  error.
- What Lisp calls something generic with is taken for the type that it looks
  like: [a number for an `i32`, a vector for what its first element
  is](lisp-interop.md#what-is-generic). Lisp has to say where that is wrong, by
  `rust:call`. A list, a symbol, a stream or a function says nothing.
- `rust:value` knows the type of an error from the function that is called in
  it. Given a `funcall`, a `rust:eval` or a variable instead, it goes by the
  value: of a variant without fields whose name two enums have, it says the
  name.
- An `:around` method on a struct's class does not reach the impls for
  types that are not structs: those are plain functions.
- Compiled Rust compares, orders, hashes and clones by
  [functions of the type](adr/0022-comparing-hashing-and-cloning-are-functions-of-the-type.md).
  Lisp has four functions of the runtime that go by the value instead,
  `clrust.runtime:rust-equal`, `rust-compare`, `rust-less` and `clone-value`,
  and a map or a set that Lisp made, with `(rust:make-hash-map)` or
  `(rust:make-btree-set)`, finds and orders its keys by the value too. A
  struct is asked for the functions of its type, so those agree with Rust
  for it. A variant without fields is a keyword, which has no type to ask:
  going by the value it is equal to itself alone, and comes where an enum
  with variants of those names declares it, whatever `impl PartialEq`,
  `impl Hash` or `impl Ord` its enum has. So a set of such an enum that Lisp
  made and handed to Rust is in another order than one that Rust made, and
  each goes on as it was made.
  A map that Rust made keeps the functions of its keys' type when Lisp puts
  into it or looks in it.
- A Rust function whose name is also a Common Lisp function, such as
  `fn describe`, takes over that name in the crate's package, and
  `cl:describe` still reaches the original. The compiler warns where
  somebody may call it from Lisp: at the prompt, in Emacs, and from
  `rust:rust`, `rust:eval` and `rust:load`. `clrust run`, `test` and `build`
  say nothing. In the package of a module it does the same, and nothing is
  said: Lisp is not read there.
- Two Rust names that fold to one Lisp name are two things, and one of them
  has the name with `~2` after it: `Berth.x` is `BERTH-X~2` beside a
  `fn berth_x`. A note says which, where the warning above is given. Which
  of two moves aside depends on what else the program declares, and at the
  prompt on which was entered first; see
  [Lisp and Rust together](lisp-interop.md#how-rust-looks-from-lisp).
- A program that is refused, and that has a function named after one of
  Common Lisp's, leaves the name taken over in its package all the same:
  `(reverse ...)` that is read there afterwards is undefined, until the
  program compiles. `cl:reverse` reaches Lisp's own.
- A compiled Lisp file defines its Rust by the names that it had where the
  file was compiled, and a Lisp that loads the file calls it by those. Where
  it cannot, since one of the things has another name in that Lisp already
  or the name is another thing's there, the file is refused before anything
  of it is defined, with `this was compiled where ...: compile it again in
  this Lisp`.
- The restarts of an index that is out of range are for an element that is
  being read. Where it is being assigned to, as in `v[9] = 5`, both leave the
  assignment out and carry on: `USE-INDEX` does not assign at the index it is
  given, and what `USE-VALUE` is given goes nowhere.

---

[All the documentation](README.md)
