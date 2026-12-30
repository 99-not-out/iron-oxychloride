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

- **No `async`**, and of `unsafe` Rust no raw pointers (so no `NonNull`), no
  unions and no functions of C's. A `use` of the standard library's brings in the
  functions, constants and types that are known here, under other names if it
  says so (`use std::fmt::Result as Written;`); one that names something
  there that is not known is accepted and ignored, where rustc would say that
  it names nothing.
- **A few things are taken that rustc refuses.** What `collect()` makes, if
  nothing ever says, is a `Vec`: `let v = (1..3).collect();` compiles, and so
  does `let x = y.into();` where nothing says what `x` is to be: it is what
  `y` is. (So a `bool` that a closure turns `into()` a number, with nothing
  to say which number, stays a `bool`: summed,
  `flags.into_iter().map(|f| f.into()).sum()`, it stops the program with an
  error of Lisp's.) `a.eq(b)`
  looks through any number of `&`s on `b`. A method is called on a number
  that nothing gave a type to, `2.pow(2)`, which is an `i32` then.
  `consts::PI` is known with no `use` of `std::f64::consts`, and an unsigned
  number has `signum`. `catch_unwind` takes any closure, whether or not it is
  `UnwindSafe`: `AssertUnwindSafe(f)` is `f`. (What a panic was raised with
  comes back as the `Box<dyn Any + Send>` that it is in Rust, but cannot be
  downcast.) And a function can have the name of something that a `use`
  brings in beside it: the name is then the function's. A path can start at
  `alloc` with no `extern crate alloc;` to say that there is one, and a crate
  that is `#![no_std]` can name `std` all the same. Two impls of one trait
  that both fit a type (E0119) are both taken, and which of them is called is
  not promised; a trait that one type derives twice is taken as well. And a
  `&mut` that is in a variable can be handed on by a plain `let` twice,
  `let a = x; let b = x;`: it is lent each time, as it is to a call, where
  rustc has moved it (E0382).
- **A method takes `self`, `&self` or `&mut self`**, which may be written
  `self: Self`, `self: &Self` and `self: &mut Self`. A `self` of another
  type, `self: Box<Self>` or `self: &Rc<Self>`, is refused by name.
- **A number that does not fit its type is refused as rustc's lint refuses
  it**, ``literal out of range for `u8` ``, and let through by
  `#[allow(overflowing_literals)]` as it is there. One such number is said
  for each function, where rustc says them all. And it is not looked for in
  the number that a variant is given, `Big = 300` under `#[repr(u8)]`, nor
  in a number that is cast where the length of an array is written,
  `[0u8; 300 as u8 as usize]`.
- **Not read:** a bound on an associated type where the trait is named,
  `impl Iterator<Item: Display>`, and a C string, `c"quay"`.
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
- **A bound is checked at each use, against one table of impls.** The
  library's impls are declared in that table, beside the program's own and
  those that a `#[derive]` writes, and
  [a check of the suite](contributing.md#the-test-suite) holds it to rustc's
  answer for nearly 60,000 pairs of a type and a bound of the library's. A bound
  that is not met is rustc's E0277, with its first line and at its place.
  Iterators and closures are outside the table: a parameter that is bounded
  by `Iterator`, `IntoIterator` or one of the `Fn` traits
  [stands for the iterator or the closure](reference/generics.md), and what
  is handed over for it and is neither is `mismatched types`, in clrust's
  words. Every iterator is taken to be `Clone` and `Debug`, and a closure to
  be what a `fn` pointer is: so a closure is shown with `{:?}`, and two
  closures or two functions are compared with `==`, where rustc refuses.
  `Sized` and `?Sized` are read and not asked, so a `dyn Error` meets
  `Into<Box<dyn Error>>`, which asks in Rust for a type that has a size.
  `Send` and `Sync` are
  [not asked in a bound](reference/threads.md), and a `dyn` type does not
  keep them: a `Box<dyn Error + Send + Sync>` is a `Box<dyn Error>`, is
  written so in a message, and is turned `into()` one, which rustc refuses.
  A bound written on a struct itself, `struct Wrapper<T: Display>`, is not
  asked where a `Wrapper` is made or named. And a tuple has the library's
  impls up to twelve long, as in Rust, but is `Clone` and `Copy` only up to
  sixteen, where Rust has those two for a tuple of any length.
- **An `impl Into<Label>` in a parameter is converted where the function is
  called,** before its body begins, and not where the body says `.into()`:
  it shows where the conversion prints, or the body returns before it. A
  type parameter is converted where the body says, as in Rust:
  `fn tagged<L: Into<Label>>(label: L)`.
- **A method of the type's own comes before a trait's, however each takes
  `self`.** rustc looks first for a method that takes the value as it is,
  among the type's own and then among its traits', and only then for one
  that takes a reference to it. Here the type's own come first. Where a
  `Sack` has a `weigh(&self)` of its own, and a trait gives it a
  `weigh(self)`, `sack.weigh()` is the type's own here and the trait's in
  Rust. In something generic the bound says which is meant, as in Rust.
- **Where the library puts values in order, it asks `Ord::cmp`.** `sort`,
  `sort_by_key`, `min`, `max`, `max_by_key`, `clamp`, a `BinaryHeap` and
  `collect` into a `BTreeSet` call the `cmp` of the type, as `binary_search`
  and a `BTreeMap` do in Rust as well. rustc's library asks `lt` in those
  places, which is `partial_cmp`. The two are one order in any type that Rust
  calls right. A type whose `PartialOrd` and `Ord` disagree is sorted by its
  `cmp` here and by its `partial_cmp` under rustc.
- **`ne`, `lt`, `le`, `gt` and `ge` can be written again, and no other
  method that a trait of the library's provides.** Where an impl of
  `PartialEq` writes an `ne` of its own, or one of `PartialOrd` an `lt`, the
  `!=` or the `<` between two such values calls it, as the method called by
  its name does. Inside a `Vec`, an array, a slice or a tuple it is `eq`
  that is asked of what is held, where rustc's library asks `ne`: of what a
  `Vec`, an array or a slice holds even for `==`, and of what a tuple holds
  for `!=`. The two differ for a type whose `ne` is not the opposite of its
  `eq`. A `max` beside a `cmp`, or a `clone_from` beside a `clone`, is
  refused: ``method `max` is not a member of trait `Ord` ``.
- **The `eq` and `ne` of a type of the library's, called as methods, go by
  a list of their own** and not by the table of impls, which is what `==`
  and `!=` go by. So `[1u8, 2].eq(&vec![1u8, 2])` is taken, which rustc
  refuses as it does `[1u8, 2] == vec![1u8, 2]` (E0277: a `Vec` is compared
  with an array, and not an array with a `Vec`). And where a program has an
  `impl PartialEq<u32> for Feet`, `vec![Feet(3)] == vec![3u32]` is carried
  out and `vec![Feet(3)].eq(&vec![3u32])` is `mismatched types`.
- **A trait with an associated constant can be made a trait object.** rustc
  refuses `&dyn Rated` for such a trait, ``error[E0038]: the trait `Rated`
  is not dyn compatible``. clrust makes the object, and a method that reads
  the constant has the one of the type that the object holds.
- **Generics stop short of** const generics (`const N: usize`, and so a
  number in angle brackets where a method is called, `as_chunks::<64>()`),
  generic associated types, an associated constant that depends on a type
  parameter,
  and `dyn Trait<T>` for a trait with type parameters. Lifetime parameters
  are parsed and ignored, and so is `for<'a>` in a bound; at the head of a
  clause of a `where`, `where for<'a> &'a T: Mul<&'a T, Output = T>`, it is
  not read. An associated type is not named in the declaration of a struct:
  for `struct Labelled<M: Meter> { last: Option<M::Out> }` it is
  ``cannot find the associated type `Out` of `M` ``. And an `impl Trait`
  is not written inside another, as the items of
  `impl IntoIterator<Item = impl Display>`.
- **Traits stop short, too.** A trait of yours can be implemented for `&T`,
  and so can an operator of the library's, and `IntoIterator`:
  `impl Add for &Grid` is what `&a + &b` calls, and `Grid + Grid` is then
  another impl's. No other trait of the library's can be, and none can for
  `&mut T` (so `for cell in &mut grid` is for the library's types alone), for
  a `dyn` type, for a closure or for every iterator at once,
  `impl<I: Iterator> Tally for I`; nor can a method of an impl for a
  reference take `&mut self`. An
  `impl` for `Box<T>` is never the one
  called: a `Box` is the value that it holds, and what `T` implements is what
  is found. (So what a `where` asks of a box, `where Box<T>: Pack`, gives the
  box no method in the body.) So a `&Box<Slate>` is taken where a `&dyn Shape` is wanted and
  only `Slate` is a `Shape`, and `Shape::area(&boxed)` is a call of
  `Slate`'s method, both of which rustc refuses. (A bound is held to it:
  `Box<Slate>` is not handed over for a `T: Shape`.) A trait object is a
  `&dyn Trait`, a
  `Box<dyn Trait>` or an `impl Trait`: there is no `Rc<dyn Trait>`, but for
  a closure, where an `Rc<dyn Fn(u8) -> u8>` is one.
  `Iterator` can be implemented by structs only. A program's own
  `impl Deref` is found by a bound and called by its name, `hold.deref()`:
  a `*hold` is not that call, and neither a method nor a field is looked for
  through it, nor is it indexed through. Of the library's types, a `&str`
  and a `&[u8]` have no `deref` to call by its name, which a
  `T: Deref<Target = str>` that is one of them would need.
  Of [a function that is named by a path](reference/traits.md#by-a-path), a
  few things differ. A method that a type of the library's has only through
  what it dereferences to is found by the type's own path, `String::trim(&s)`
  or `Vec::first(&v)`, where rustc finds none. `Named::made()`, by the
  trait's path, has to be told its type where it stands: where only what is
  done with the value afterwards says which type it is, it is
  `type annotations needed`. A function of a trait is not called by the
  path of an associated type, `Self::Unit::default()`: it is
  `<Self::Unit as Default>::default()`, or `Default::default()`. A function
  that is handed on is typed where it
  stands, as the closure that calls it: `let shown = ToString::to_string;`,
  which rustc types by the call that comes after, is refused. Of a trait of
  the program's, `let count = Tally::count;` is the function of the one type
  that has the trait, and where several have it, it is
  `type annotations needed`, until the type is said:
  `<Tin as Tally>::count`. And `f64::from`
  is not handed on in a program that has an `impl From` for `f64` of its own.
  `f.debug_struct()` and the other `Formatter`
  builders are not there; `write!` is. Of the traits that formatting asks
  for, a program implements `Display` and `Debug`: `LowerHex`, `Binary` and
  the others are not known, and a `fmt` cannot hand on to that of a number,
  `self.0.fmt(f)`. Of the two traits named `Write`, a program implements the
  one of `std::io` and not the one of `std::fmt`. A trait with a method
  that asks more of `Self` in a `where` of its own, `where Self: Laden`, can
  be made a trait object, which rustc refuses (E0038).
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
  `&&(mut depth)` and then does not fit; `ref mut rest @ ..` in the pattern
  of an array that is held by value; and an end of a range that is named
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
- **And of a few other things.** An `impl Drop` for an enum that has a
  variant without fields is refused: such a variant is a Lisp keyword, which
  does not know what enum it belongs to. A closure that moves a field out
  from behind a `Box` takes the whole `Box`, and `let _ = x;` in a `move`
  closure still takes `x`. An `FnOnce` that is called as anything but a
  variable or a field, the result of another call for one, is dropped at the
  end of its statement or with its owner. A clone or a copy of a closure that
  owns nothing shares the variables it took by value with the original, which
  shows only if it changes them. A `map.entry(key)` that is never used does
  not drop its key. Variables of the `rust>` prompt are never dropped. And
  what was compiled before a crate had its first `Rc`, `impl Drop` or borrow
  of a `RefCell`, at the prompt or by an earlier `rust:rust`, drops nothing
  until it is compiled again. What was to be put in a place is not dropped
  when the place is not to be had: the new value of `v[9] = value` where the
  index is out of range, and of `*cell.borrow_mut() = value` where the cell
  is lent. Nor is an error dropped by the `unwrap` or the `expect` that
  panics with it, nor a constant that is only looked into, `LIMIT.0`. A
  `Copy` type that writes its own `clone` has it called by `[mark; 2]` and
  by `copied()`, where Rust copies. `mem::forget` and `ManuallyDrop` are not
  there.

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
- **[Macros](reference/macros.md) are called by
  name.** A macro is not an item here: a `use` of one is refused, and so is a
  path to one through a module, `util::helper!`. The paths that there are
  are `crate::name!`, for a macro that is exported, and the library's
  `std::name!`. The standard library's `env!`, `option_env!`, `include!`,
  `include_str!`, `include_bytes!` and `format_args!` are refused by name,
  and those that are known are read only where an expression is: `concat!` is
  no pattern here. There are no procedural macros: `#[derive]` knows the
  library's nine traits, and a macro that needs more than `macro_rules!` can be
  [written in Lisp](lisp-interop.md#macros-written-in-lisp). What a macro matches as a fragment has to be
  Rust that clrust reads, so syntax that is missing here is missing in a
  call's arguments too, unless it is only passed on as `tt`. Where a call is
  wrong rustc sometimes reads on and says more, or says it of another token:
  clrust says the first thing that is wrong, in rustc's words where it has
  them. Where rustc lists what could have come at a place, `expected one of`
  and six tokens, clrust names one. Where what a macro wrote stops short,
  rustc says that the expansion `ends with an incomplete expression`: clrust
  says so where an expression or the path of a macro was cut short, and
  elsewhere says what it expected and that the expansion ended. Of a name
  where an item was to begin clrust has rustc's words. Of some other words
  there, `unsafe` or `default` before a name, a keyword in the wrong case,
  rustc has more to say than clrust's `expected an item`, and a macro that
  is called there by a longer path is refused as such a path is anywhere:
  so is one whose name a macro matched with types, or as a longer path.
  Among items, after a visibility that no item follows, rustc goes on to say
  that what comes next is no item, or is left unread: clrust says the
  visibility. What rustc says as it reads what a rule might match as an
  `item`, of a `pub` on a macro in it, is said by clrust only where that
  rule is the one that fits. Where statements are, a call in braces after a
  `pub` is an expression to rustc, and here the statement that it would be
  without the `pub`; and attributes in front of a `$reach:vis` that matched
  nothing are an item's here, where rustc takes an expression too. A
  pattern in which a repetition of nothing can be gone round without end
  keeps rustc matching until it is stopped: clrust refuses the call. `vec!`,
  `assert_eq!`, `dbg!` and `matches!` are `macro_rules!` macros in rustc's
  library, which say `no rules expected` of what they cannot take: here they
  say that an expression was expected. `$$` and `${...}` in what a rule
  writes, which rustc keeps for later, are tokens like any others here. What
  is wrong with the types of what a macro wrote is pointed at where rustc
  points, unless the macro is in another file or an earlier line of the
  prompt: then it is pointed at the call, or at the caller's token where
  rustc would point at a `$name` in the other file. Types that do not fit,
  or a move, at a token that two functions handed on to the same `$name` are
  one mistake here: rustc says it of each function, where it has anything
  more to show of each. An exported macro that another macro writes, or that
  is in the file of a `mod name;` which a macro writes, is known only below
  the call that writes it. The standard library's own macros count nothing
  towards the depth that
  `#![recursion_limit]` limits. A macro that is defined at the prompt sees
  the prompt's variables as they are when it is called. What a failed
  `assert!` says of its condition is broken into lines as rustc breaks it,
  but for a line that is too long inside a pattern, which is left whole.
  `rust:macroexpand`
  leaves the calls inside what it shows as they are, as Lisp's does, and the
  printer does not break a long line.

## Modules, tests and `#[cfg]`

- **[Modules](reference/modules.md) stop at the crate, and at the function.**
  There is one crate, with the library's three, `std`, `core` and `alloc`.
  An `extern crate` of any other is E0463, and a `use` of another crate's is
  an unresolved import. A macro of the library's is called under one of
  those three names or under none: after `extern crate alloc as heap;` it is
  still `alloc::vec!`, and not `heap::vec!`. What a block declares, a
  function or a constant, a
  struct or a trait, is known in that block alone, as in Rust; Lisp knows it
  by its name and what it is declared in, `HALF#PORT`. A module is the one
  thing that a function declares which is kept in the module around the
  function: two functions that each declare a `mod` of one name are refused
  here unless the two are declared alike, where rustc tells them apart. A
  trait's methods can be called wherever a value has them, without the `use`
  of the trait that rustc asks for; so two traits that are declared in two
  blocks, and give one type a method of one name, are
  `multiple applicable items` here. A function that is typed at the `rust>`
  prompt can declare items in its body; a block that is typed there by
  itself, or in a `let`, cannot. `#[path]` is refused. The file of a module,
  opened in Emacs, is compiled as a program of its own: `C-c C-c` on the
  `mod name;` line of the file that declares it compiles it as the module
  that it is, from what is on disk. A `pub use ... as` another name, and a
  `pub use` of a module, give Lisp no new symbol and no new package: Rust
  code can use the new path, and Lisp uses the old one. `lisp!` and the
  names of an `extern "Lisp"` block are read in the crate's package, whatever
  module they are written in.
- **[Tests](reference/tests.md) are run one after
  another**, in the thread that asked for them, where Rust starts a thread
  for each: `--test-threads` is taken and ignored, and no other option of
  Rust's test runner is known but `--exact`, `--ignored` and
  `--include-ignored`; one that is not known ends the run with 101, as it
  does Rust's. There are no benchmarks and no tests in doc comments. A file
  in a crate's `tests/` directory is a program that uses the crate as another
  crate would, and there is one crate: such tests are not run.
  A `#[should_panic]` or an `#[ignore]` that is written wrongly is not said
  to be. The report does not say where a panic was.
- **`#[cfg]` is honoured where it is usually written:** on an item, a member
  of an impl or a trait, a field, a variant, a match arm, a field of a struct
  literal, and a statement or block. On a parameter, a type parameter, an
  element of an array or an argument of a call it is a syntax error.
  `#![cfg(...)]` at the top of a file is ignored. `rust:*cfg*` has the names
  listed [on the page about `#[cfg]`](reference/cfg.md) and no others: not
  `target_feature`, nor `target_has_atomic`. `cfg!(test)` is true at the
  `rust>` prompt and under `clrust eval`, as it is under `clrust test`: only
  a file that is run or built is compiled without its tests.

## The standard library

- The standard library is a subset: the common methods of integers, floats,
  `char`, `str`/`String`, slices/`Vec`, `Option`, `Result`, `Ordering`,
  iterators, `HashMap`, `HashSet`, `BTreeMap`, `BTreeSet`, `VecDeque`,
  `LinkedList`, `BinaryHeap`, `Reverse`, `Range`, `RangeInclusive`, `Rc`,
  `Weak`, `RefCell`, `Cell`, `PhantomData`, `Duration`, `Instant` and
  `SystemTime`; `swap`, `replace`, `take`, `drop`, `size_of`,
  `size_of_val` and `align_of` from `std::mem`; `black_box` and `spin_loop`
  from `std::hint`; `once`, `empty`, `repeat`, `repeat_n`,
  `repeat_with`, `from_fn`, `successors` and `zip` from `std::iter`;
  `catch_unwind` and `AssertUnwindSafe` from `std::panic`; `std::fs`,
  `std::path` and the readers and writers of `std::io`; `args`, `var`,
  `set_var`, `remove_var`, `current_dir` and `temp_dir` from `std::env`;
  [the threads, locks, channels and atomics](reference/threads.md) of
  `std::thread` and `std::sync`; and
  [`std::process`](reference/processes.md). A missing one is a
  compile error naming the method. `std::num::Wrapping` is not there: the
  numbers have `wrapping_add` and its kin. Nor are `Cow`, `Box::leak`,
  `ilog`, `String::as_mut_str` and `into_boxed_str`, `Vec::as_mut_slice`,
  `mem::discriminant`, a slice's `is_sorted`, `partition_point`,
  `starts_with` and `ends_with`, `std::fmt::Error` written as a value,
  and `into_iter` on an `Option`, so that a `for` cannot go over one. A
  `PhantomData<String>` is shown by `{:?}` as that, and by rustc with the
  whole path of the type, `PhantomData<alloc::string::String>`. Of
  `std::any::Any` there is the type of what a panic was raised with,
  `Box<dyn Any + Send>`, and no more: a program puts nothing in such a box,
  and `downcast`, `is` and `type_id` are not there. And a function of the
  library's that is named with its types and kept as a value loses them:
  `iter::repeat_with(Vec::<u8>::new)` is asked for the type, and
  `iter::repeat_with(|| Vec::<u8>::new())` is not.
- **A few of the library's impls are known and not carried out.** A bound
  that names one is met, and the program that uses one is refused in
  clrust's words: ``trying a `&[u8]` as a `&[u8; 4]` is in Rust's library,
  and clrust does not carry it out yet``. A slice is tried as an array,
  `[u8; 4]`, and not as a reference to one. A `LazyCell` and a `LazyLock`
  are not made `From` a value, and what one has made is read through it and
  not changed. Nothing is written into a `&mut [u8]` as it is into a file.
  What a panic was raised with is not dereferenced, and a `Box` of a trait
  object is not made a `&dyn Any`. `()` is not extended, and a pair of
  collections is neither extended by pairs nor collected into: `unzip` makes
  one. One coercion is missing beside them: a `Box<[u8; 2]>` is not taken
  where a `Box<[u8]>` is wanted, which is made from a `Vec` instead.
- **The other collections are simple inside.** A `VecDeque` and a
  `LinkedList` are vectors, as a `Vec` is: what is put at the front, or taken
  from it, moves everything behind it along by a place. A `BTreeMap` and a
  `BTreeSet` are a row kept in order: a key is found by halving the row, and
  one that goes in or comes out moves what is on the shorter side of it. So
  the answers are Rust's, and the order of everything that can be seen, but
  a queue of a million, or a map filled a key at a time in no order, costs
  more here than there. A `BinaryHeap` is a heap in a vector, as Rust's is.
  `map[key]` takes the key with or
  without its `&`, `BTreeMap::range` takes a range that is written out and
  no other, and `BinaryHeap::peek_mut` is not there.
- **There is one hasher.** `DefaultHasher` is the one, and
  [its numbers are rustc's](reference/hashmap.md#hashing). An `impl Hasher`
  of a program's own is refused, and `BuildHasher`, `RandomState`,
  `HashMap::with_hasher`, `hash_one` and `Hash::hash_slice` are not there.
  The number is clrust's own, and not rustc's, for the few types of the
  library's whose hash is not written out: an `io::ErrorKind`, a `FileType`
  and an `Ordering` of the atomics. (An `Instant` and a function have another
  number each time a program runs, under rustc as well.) And a map is asked
  for a key by what the library's types lend, a `&str` for a `String` or a
  `&Plot` for an `Rc<Plot>`, and not by what an `impl Borrow` of the
  program's lends: `ages.get("ada")` of a `HashMap<Name, u32>` beside
  `impl Borrow<str> for Name` is `mismatched types`.
- **A range is a value where it is kept, and only an iterator where it is
  gone through.** `let beds = 2..6;` is a `Range`, as it is in Rust: a
  struct with its `start` and `end`, that can be kept in a field or a `Vec`,
  compared, shown with `{:?}`, asked `contains`, `len` and `is_empty`, given
  as an index or to `drain`, and gone through, since it is an iterator
  besides. So is `1..=4`, a `RangeInclusive`. A range that is written where
  it is gone through (`for i in 0..n`, `(0..n).map(..)`, `zip(0..n)`, what a
  function hands back as an `impl Iterator`) is never made into a struct:
  it is counted through as it stands. What is left out: `a..`, `..b`, `..=b`
  and `..` are written where an index or a method wants them, `row[2..]` or
  `drain(..)`, and `a..` is an iterator, but they are not values with fields.
  `RangeFrom`, `RangeTo`, `RangeToInclusive` and `RangeFull` can be named,
  and nothing is of those types: `let rest = 2..;` is an iterator and no
  index, and `RangeFrom { start: 2 }` is refused. And `len()` is there for a
  range of any integers, where rustc has it for the smaller ones alone.
- **Whether an iterator has a back, and knows its length, is found out as the
  program runs.** A range, the iterators of a `Vec`, `chars()`,
  `char_indices()`, `split()` and its kin, `lines()`, and what `map`,
  `filter`, `rev`, `enumerate`, `zip`, `chain`, `take`, `skip` and `step_by`
  make of those can be taken from the back: `rev()`, `next_back()`,
  `nth_back()`, `rfind()`, `rfold()`, `rposition()`. `len()` is there where
  the count is certain. Asked of an iterator that has no back (`from_fn`,
  `take_while`, a `HashMap`'s, one of the program's own) or does not know its
  length (a `filter`), these are a panic when the program runs, where rustc
  refuses to compile it. And `text.split(' ').enumerate().rev()`, which rustc
  refuses because a `Split` does not know its length, runs here. A program
  cannot say either of an iterator of its own: `DoubleEndedIterator` and
  `ExactSizeIterator` are not there to implement.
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
- **What is looked for in text, joined or summed is checked, a little more
  freely than rustc checks it.** `text.contains(5)`, `vec![1, 2].join(",")`
  and a sum of `char`s are refused, with rustc's numbers and words. But a
  `&char` is taken as something to look for, and so is a pattern behind more
  `&`s than Rust allows; a `Vec<&String>` is joined; and numbers behind more
  than one `&` are summed. `trim_matches("x")` is accepted, where rustc will not look for a
  string from both ends. A closure that is to say of each `char` whether it
  is the one, and takes something else, `|n: u8| n > 1`, is not refused
  (E0631): it is a Lisp type error when it is called. Rows are not joined
  with anything between them, `rows.join(&0)`: `concat()` is there. And
  `println!("{}", depths.iter().sum())`, where nothing says what the sum is
  to be, is accepted (E0283).
- **`{:?}` shows an iterator only where it is made.**
  `println!("{:?}", depths.iter())` prints `Iter([1, 2, 3])`, as rustc does,
  and so do the iterators of the other collections, `chars()` and `bytes()`,
  where the call that makes one is itself what is printed. An iterator that
  is in a variable, or that `map` or another adaptor made, is refused when
  the program is compiled: every iterator is one type here, and cannot say
  which it is. Collect it, and print that. What the iterator of a `HashMap`
  or a `HashSet` shows is in the order that clrust keeps them in. (The
  `rust>` prompt shows the value of a line that is an iterator as
  `<iterator>`.) A closure is shown, as `<closure>`, where rustc has no
  `Debug` for one. And `{}` takes an iterator of `char`s, and shows the
  text.
- `{:x?}`, `{:X?}` and `{:p}` are not there. Which characters `{:?}` shows by
  number, as it does `'\u{a0}'`, is asked of SBCL's Unicode tables. Those of
  SBCL 2.6.11 and rustc 1.100 give the same answer for every character; a
  character that is new to one of two other versions may be shown differently.
- `String::from_utf8_lossy` gives a `String`, not a `Cow<str>`.
- `f.to_int_unchecked()` on a number that does not fit is undefined in Rust.
  Here it gives what rustc's code gives on the same kind of machine. On ARM64
  the conformance run compares that with rustc. For x86-64 it is written from
  the definition of the instruction, and has not been run.

## Files, streams and the environment

- **Files and streams stop short of** `Seek` (so of `seek`, `rewind` and
  `SeekFrom`), `try_clone`, `set_current_dir`, `LineWriter`, `Read::take` and
  `chain`, `io::sink` and `io::empty`, `as_raw_fd` and the rest of
  `std::os`, and a file's permissions and times. A
  program cannot implement `BufRead`: it implements `Read`, and wraps the
  reader in a `BufReader`. `Read` and `Write` can be implemented for structs
  only. In Rust a `VecDeque<u8>` is a reader and a writer, and here it is
  neither. A `File` cannot be put in another's place through a reference:
  `*file = File::open(..)?`, where `file` is a `&mut File`, is an error when
  it runs. `write!` gives a writer of your own its text in one piece, where
  Rust gives it part by part.
- **Nothing is held back in a buffer**, since a `BufWriter` is not flushed
  when it goes out of scope. It passes every write straight on, and a
  `BufReader` around a file, a Lisp stream or bytes reads nothing ahead:
  `{:?}` shows its buffer as `0/8192`, and `buffer()` and `capacity()` are
  not there.
  `BufWriter::into_inner` has nothing left to write, and gives a
  `Result<W, io::Error>`. A writer of the program's own gets the same bytes
  as under rustc, in other portions: `write!` hands it the whole text in one
  `write_all`, where rustc's makes a call for each piece of the format.
- **The environment stops short of** `env::vars` and `env::var_os`. The
  `OsString` in a `VarError::NotUnicode`
  is the text that the bytes decode to, with U+FFFD where they are not UTF-8:
  an `OsString` is text here.
- What the system's error numbers mean as `io::ErrorKind`s is checked against
  rustc on macOS, number by number. The table for Linux is written from the
  kernel's numbering, and has not been run.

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
- **A type that does not fit is said in clrust's own words**, with no
  number: `mismatched types`, where rustc has E0308. (It has rustc's number
  and place in a few cases: what is on the right of an operator or between
  the brackets of an index, and what a method of the library's that is called
  by its path is given to be called on, `Clone::clone(sloop)`.) Where it
  is what a method gives that does not fit, `let n: u8 = name.len();`,
  clrust points at the name of the method and rustc at where the whole
  expression begins; and of a tuple that is written out, rustc points at
  the part of it that does not fit, and clrust at the tuple. So is
  an assignment to what is not `mut` (E0384, E0596), a call with the wrong
  number of arguments (E0061), and a `for` over what is no iterator (E0277).
  A method that is not there is rustc's E0599 where it is certain that Rust
  has none: on a type of the program's own, on a type parameter that no
  bound gives it to, and for a name that a trait of the library's gives. On
  a type of the library's or a number it is
  ``no method named `ilog` found for type `u32` ``, without the number, and
  a function that is looked for by such a type's path is
  ``cannot find function `Box::leak` in this scope``: either is as likely to
  be missing here as to be a mistake, and
  [the scores](conformance.md) count them as gaps of the library.
  What is moved or borrowed wrongly has rustc's number and rustc's words. So
  has a bound that is not met (E0277, and E0271 where it is an associated
  type that differs), an operator that a type has not (E0369, E0368, E0600),
  an index that will not do (E0608, E0277), a `match` that leaves a case out
  (E0004), a `let` whose pattern can fail (E0005), and a name that a pattern
  binds twice or in one alternative only (E0415, E0416, E0408). Some of
  rustc's words are here without the number: `type annotations needed`
  (E0282), and a field that a struct literal
  names and the struct has not (E0560, and without the word `struct`). A
  cast that cannot be made is ``cannot cast `&str` as `u8` ``, whichever of
  its numbers and wordings rustc has for it. And a `use` that begins with
  `::` and names a module of the program is E0433 to rustc, and an
  unresolved import, E0432, here.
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
  path is. `ToOwned::to_owned(&x)` and `Add::add(x, y)` of a type that has
  neither are two errors to rustc and one here. By a trait's path, a method
  of the iterators is said not to be there (E0599), where rustc says that
  the type is no iterator (E0277). What an expression is after one of these
  errors is not known, so what rustc goes on to say of the result is not
  said; and in a function where a name was not found, a method that is not
  there is not said either.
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
