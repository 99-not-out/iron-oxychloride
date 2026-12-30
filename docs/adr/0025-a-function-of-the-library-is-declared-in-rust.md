# 0025. A function of the library is declared in Rust, and rustc is asked about each

- Status: accepted
- Date: 2026-12-30

## Context

What the library's types implement is declared in Rust and held to rustc
([0021](0021-every-impl-is-in-one-table.md)). What its functions are is
not. Some 760 functions and methods are entries in ten files of Lisp,
4,759 lines: each a signature, written as lists of Lisp for the types,
and a function that makes the form for a call. An entry is found by the
kind of the type and the name, in a table for each family of types, and
there are four ways in: for a method, for a function by its path, for a
constant, and for a function of a trait by its path.

- **A bound cannot be written.** Where Rust says `P: AsRef<Path>` or
  `I: IntoIterator<Item = T>`, the entry has one of some twenty made-up
  kinds of parameter, `:path-like` and `:into-iter`, each read by code of
  its own; 37 entries ask the table by hand instead.
- **What a method lends and what it keeps is not in its entry.** It is in
  lists of method names in the checks of ownership: 396 names in ten
  lists of `borrows.lisp`, and five lists more elsewhere. A method that is
  in no list lends nothing. Seen on 30 December 2026, of eighteen methods
  that lend, four are let through: `Rc::get_mut`, `Mutex::get_mut`,
  `Peekable::peek` and `Path::display`. With the first, a value is
  changed under its other owner, and the program prints 2 where rustc
  refuses it (E0502).
- **Nothing compares a signature with rustc's.** A signature is right as
  far as a test program has tripped on it. The review of December 2026
  measured that the library has 93% of the methods that the three
  corpora call and 58% of those that they do not: it was filled in as
  programs asked.

A function of a program's has none of this. Its bounds are in its
signature and are asked of the table, in a generic body they decide what
is called ([0023](0023-what-a-generic-body-calls-is-decided-by-its-bounds.md)),
and what it lends is read from its signature: eight programs in the
shapes that the library's declarations need (a result that borrows from
`self`, from one argument and not the other, a struct with a lifetime, an
iterator that keeps what it was handed) each get rustc's verdict today.

## Decision

- **Each function, method and constant of the library is declared in
  Rust,** in its module
  ([0024](0024-the-library-is-a-crate-with-rusts-modules.md)): its name,
  how it takes `self`, its parameters, its result and its bounds, as
  Rust's library has them. It has no body, which only the library's text
  may leave out: `pub fn push(&mut self, value: T);`. The families are
  written with `macro_rules!`, as the impls are.
- **What a call becomes is said in Lisp, under the function's path.**
  Where it is a call of one function of the runtime's with the same
  arguments, the declaration names it, `#[lisp = "vec-push"]`, and that is
  all there is to write. Otherwise a function in Lisp makes the form,
  from the forms of the arguments and the types that the call settled. A
  declaration with neither stops the build, and so does a function in
  Lisp that no declaration is for.
- **A call is checked as a call of a program's function is,** by one kind
  of signature. The made-up kinds of parameter go: each is the bound that
  Rust has, asked of the table.
- **A method is found on the type, and then on what the table says the
  type dereferences to.** What a slice has is declared once, for `[T]`,
  and a `Vec<T>` and an array find it there, as in Rust.
- **What a function lends and what it keeps is read from its signature,**
  by the rules that read a program's. The lists of names go.
- **rustc is asked about every declaration.** For each, a script writes a
  line of Rust that compiles only if Rust's library has that function, at
  that path, taking and giving those types under those bounds; and for
  each bound a line with the bound left out, which must not compile. What
  rustc says is written down as the expected outputs are, and the suite
  compares. A declaration that has to differ is listed in the check with
  the reason, and in [known gaps](../known-gaps.md).
- **Iterators stay one type** (0021). A function that hands one back is
  declared so, `-> impl Iterator<Item = &T> + '_`, and what every iterator
  has is declared in the trait.
- **The move is made a family of types at a time.** Until a family has
  moved, the old table answers for it; when all have, the old tables and
  their four ways in are gone. Nothing changes for a valid program but
  what the above makes right.
- **What is known to be missing is declared as well, and marked.** A
  function that Rust has and that is not made here is `#[unsupported]`,
  and the four of the conversions, of which a call becomes what the two
  types say, are `#[conversion]`: the build stops at any other declaration
  that nothing in Lisp says the meaning of.

## Consequences

- To add a method is to write a line of Rust and to ask rustc about it;
  and where the runtime has not the function, to write that.
- A call of the library with the wrong types, the wrong `self` or a bound
  unmet is refused by the code that refuses it for a program's function,
  in the same words.
- The four methods above lend what they lend. So does every method that
  is added, from the day it is declared.
- What the library has can be counted, against any list of what Rust
  has.
- A program's own `impl Deref` could be followed by the same lookup. It
  is not, until a call through it is carried out as well:
  [known gaps](../known-gaps.md) keeps its sentence.
- The check asks one way. It finds a declaration that takes what Rust's
  does not, and a bound that Rust has not. It does not find one that
  takes less than Rust's does: `partition`, declared as giving two
  `Vec`s, compiles as well as the real one. That is still found as it is
  today, by a program that wants more.
- Unwelcome: the library's text is not Rust that rustc compiles. A
  function without a body is ours alone to read, and so is our one type
  of iterator. The check is the bridge.
- Unwelcome: where a list of names was lenient and the signature is not,
  a valid program could be refused, which the project does not allow
  itself. Each family is moved with the three corpora run before and
  after: rustc has passed every program in them.
- Unwelcome: the move is long, some 760 declarations, and while it lasts
  the library has two forms.
- Unwelcome: a method is found through the table and not by a `case` on
  its name. Measured when all had moved, on 236 programs of the suite and
  of the corpora: turning one into Lisp takes 3.1 milliseconds where it
  took 2.8, with what the module tree costs in it. (What SBCL then does
  with the Lisp takes several times that, and has not changed.)

## Alternatives weighed

- **The signature as a string beside its function in Lisp,**
  `("fn sort(&mut self) where T: Ord" vec-sort)`. One place for a method,
  always. But the module tree would need a second notation; the text
  would be Rust that no editor reads as Rust; and the traits and impls
  are in `.rs` files already.
- **A slot for bounds in the entries as they are.** The smallest change.
  It leaves a private notation for what Rust's syntax says, and the
  lending would want another.
- **Writing the declarations from Rust's own source, or from rustdoc's
  output.** They would be complete at once. But that text is not in the
  public domain and this project is: a declaration here is written in our
  own words, and the fact in it is checked by asking rustc.
- **Asking rustc only where a test fails.** That is today, and its 93%
  against 58%.
