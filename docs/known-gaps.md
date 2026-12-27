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
  nothing ever says, is a `Vec`: `let v = (1..3).collect();` compiles. A
  number that nothing gave a type to is turned `into()` whatever is wanted of
  it. `a.eq(b)` looks through any number of `&`s on `b`. A trait that asks
  arithmetic of its implementors, `trait Element: Add<Output = Self>`, is met
  by `bool`. `catch_unwind` takes any closure, whether or not it is
  `UnwindSafe`: `AssertUnwindSafe(f)` is `f`. (What a panic was raised with
  comes back as the `Box<dyn Any + Send>` that it is in Rust, but cannot be
  downcast.) And a function can have the name of something that a `use`
  brings in beside it: the name is then the function's. A path can start at
  `alloc` with no `extern crate alloc;` to say that there is one, and a crate
  that is `#![no_std]` can name `std` all the same.

## Generics and traits

- **Something generic is checked when it is used.** rustc checks the body of
  a generic function once, against its bounds. clrust checks it for each set
  of types it is used with, as a C++ compiler does a template. So a generic
  function that nothing uses is parsed and no more, and a body can do what
  its bounds do not promise, as long as every type it is used with can do it.
  An error in a body names the types it was being compiled for. Bounds are
  checked at each use, with two gaps: every struct and enum counts as `Debug`,
  `Clone` and `PartialEq` (see `#[derive]` below), and a bound written on a
  struct itself, `struct Wrapper<T: Display>`, is not checked.
- **Generics stop short of** const generics (`const N: usize`, and so a
  number in angle brackets where a method is called, `as_chunks::<64>()`),
  generic associated types, an associated constant that depends on a type
  parameter,
  and `dyn Trait<T>` for a trait with type parameters. Lifetime parameters
  are parsed and ignored, and so is `for<'a>` in a bound.
- **Traits stop short, too.** A trait of yours can be implemented for `&T`,
  and so can an operator of the library's, and `IntoIterator`:
  `impl Add for &Grid` is what `&a + &b` calls, and `Grid + Grid` is then
  another impl's. No other trait of the library's can be, and none can for
  `&mut T` (so `for cell in &mut grid` is for the library's types alone), for
  a `dyn` type or for a closure; nor can a method of an impl for a reference
  take `&mut self`. An
  `impl` for `Box<T>` is never the one
  called: a `Box` is the value that it holds, and what `T` implements is what
  is found. A trait object is a `&dyn Trait`, a
  `Box<dyn Trait>` or an `impl Trait`: there is no `Rc<dyn Trait>`.
  `Iterator` can be implemented by structs only. A bound that names
  `Borrow` or `IntoIterator` is held to for the library's types and for the
  impls of the program; where neither says that it is met, it is taken to be.
  A trait's method is not a value: write `|s| s.volume()`, not
  `Solid::volume`. (A method of a built-in type is one under the type's name,
  `Result::is_ok` or `str::trim`. Under a trait's it can be called,
  `ToString::to_string(&n)` or `Iterator::sum(it)`, but not handed on:
  write `|n| n.to_string()`, and `|x| x.into()` for `Into::into`.)
  `f.debug_struct()` and the other `Formatter`
  builders are not there; `write!` is. The body of a method that a trait
  provides is checked as something generic is: for each type whose `impl`
  leaves the method as it is, and not at all in a trait that nothing
  implements.
- `#[derive]`: `PartialOrd`, `Ord`, `Default` and `Copy` do what they say.
  `{:?}`, `.clone()` and `==` work on every struct and enum, whether or not
  it derives `Debug`, `Clone` and `PartialEq`.

## Moves, borrows and drops

- **The borrow checker refuses only what it is sure of.**
  [Moves are checked](reference/moves.md), and so is mutability
  (`let` versus `let mut`, `&` versus `&mut`), and so is
  [what is lent](reference/borrows.md): that page says what is
  left out. Nothing at run time depends on any of it: a reference that
  outlived its variable would keep the value alive. Only
  [a `RefCell` counts its borrows](reference/refcell.md) as the
  program runs.
- **Dropping stops short of iterators.** An iterator that owns what it gives
  out (`v.into_iter()`, `drain(..)`) and is left before its end does not drop
  the rest, though a `for` over a `Vec` does. An adaptor that throws items
  away (`filter`, `skip`, `step_by`, `count`, `last`, `nth`) does not drop
  them, nor does `into_keys` drop the values. A closure that owns something
  and is handed to a lazy adaptor such as `map` is never dropped. Nor are the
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
  until it is compiled again. `mem::forget` and `ManuallyDrop` are not there.

## Macros

- **[Macros](reference/macros.md) are called by
  name.** A macro is not an item here: a `use` of one is refused, and so is a
  path to one through a module, `util::helper!`. The paths that there are
  are `crate::name!`, for a macro that is exported, and the library's
  `std::name!`. The standard library's `env!`, `option_env!`, `include!`,
  `include_str!`, `include_bytes!` and `format_args!` are refused by name,
  and those that are known are read only where an expression is: `concat!` is
  no pattern here. There are no procedural macros: `#[derive]` knows the
  traits said above, and a macro that needs more than `macro_rules!` can be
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
  the prompt's variables as they are when it is called. `rust:macroexpand`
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
  `target_feature`, nor `target_has_atomic`.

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
  numbers have `wrapping_add` and its kin.
- **The other collections are simple inside.** A `VecDeque` and a
  `LinkedList` are vectors, as a `Vec` is: what is put at the front, or taken
  from it, moves everything behind it along by a place. A `BTreeMap` and a
  `BTreeSet` are a row kept in order: a key is found by halving the row, and
  one that goes in or comes out moves what is on the shorter side of it. So
  the answers are Rust's, and the order of everything that can be seen, but
  a queue of a million, or a map filled a key at a time in no order, costs
  more here than there. A `BinaryHeap` is a heap in a vector, as Rust's is.
  None of them asks that its keys have an `Ord`: a `BTreeMap<f64, u8>` and
  a `BinaryHeap<f64>` are accepted here. `map[key]` takes the key with or
  without its `&`, `BTreeMap::range` takes a range that is written out and
  no other, and `BinaryHeap::peek_mut` is not there.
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
  `drain(..)`, and `a..` is an iterator, but they are not values with fields,
  and `RangeFrom`, `RangeTo`, `RangeToInclusive` and `RangeFull` are not
  types that can be named. And `len()` is there for a range of any integers,
  where rustc has it for the smaller ones alone.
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
  refuses because a `Split` does not know its length, runs here.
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
  `chain`, `io::sink` and `io::empty`, and a file's permissions and times. A
  program cannot implement `BufRead`: it implements `Read`, and wraps the
  reader in a `BufReader`. `Read` and `Write` can be implemented for structs
  only. A `File` cannot be put in another's place through a reference:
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
  number: `mismatched types`, where rustc has E0308. So is a method that is
  not there (E0599), a `match` that leaves a case out (E0004), and an
  assignment to what is not `mut` (E0384, E0596). What is moved or borrowed
  wrongly has rustc's number and rustc's words.

## From Lisp

What Lisp does to a Rust value is checked only as far as its Lisp type
goes: Lisp can put a string in a `Vec<i32>`, and Rust will find out when it
uses the element. [What Rust cannot promise
here](lisp-interop.md#what-rust-cannot-promise-here) is the longer account.

- From Lisp, a `File` opened for both reading and writing has a trap that is
  SBCL's (2.6.11): straight after a read, the first `write-char`, `terpri` or
  `write-byte` on such an unbuffered stream is lost. `write-string` and
  `write-sequence` are not affected, and they are what Rust's own writes use.
- Redefining a struct with a different shape leaves old instances obsolete
  (the compiler warns), and its trait methods have to be compiled again, as
  its own methods do.
- An `:around` method on a struct's class does not reach the impls for
  types that are not structs: those are plain functions.
- A Rust function whose name is also a Common Lisp function, such as
  `fn describe`, takes over that name in the crate's package; the compiler
  warns, and `cl:describe` still reaches the original. In the package of a
  module it does the same, and nothing is said: Lisp is not read there.
- The restarts of an index that is out of range are for an element that is
  being read. Where it is being assigned to, as in `v[9] = 5`, both leave the
  assignment out and carry on: `USE-INDEX` does not assign at the index it is
  given, and what `USE-VALUE` is given goes nowhere.

---

[All the documentation](README.md)
