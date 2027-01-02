# A macro writes Rust as the program is read

`macro_rules!` is here as Rust has it. A macro is matched against the tokens
of its call and writes Rust in the call's place, while the program is being
read. The other kind, which is a Rust function in a crate of its own and has
`#[derive(..)]`s and attributes as well, has [a page to
itself](procedural-macros.md).

```rust
struct Light {
    name: &'static str,
    flashes: u32,
    period: u32,
}

macro_rules! lights {
    ($($name:ident: $flashes:literal every $period:literal s),+ $(,)?) => {
        [$(Light { name: stringify!($name), flashes: $flashes, period: $period }),+]
    };
}

macro_rules! longest {
    ($only:expr) => { $only };
    ($first:expr, $($rest:expr),+) => {{
        let rest = longest!($($rest),+);
        if $first > rest { $first } else { rest }
    }};
}

fn main() {
    let chart = lights![skerry: 3 every 15 s, bar: 1 every 5 s, mole: 2 every 10 s];
    for light in &chart {
        println!("{}: Fl({}) {}s", light.name, light.flashes, light.period);
    }
    let rest = 4;
    println!("{} {}", longest!(chart[0].period, chart[1].period, chart[2].period), rest);
}
```

A `macro_rules!` macro is expanded by the parser. A call is matched against
the rules of its macro, the first rule that fits writes tokens, and those are
read where the call stood: as an expression, as statements, as items, as a
type, as a pattern, or as what an `impl` or a trait holds, whichever was
being read there. Nothing of a macro is left in the Lisp that comes out.

The rules are rustc's. A rule can ask for every kind of fragment (`block`,
`expr`, `ident`, `item`, `lifetime`, `literal`, `meta`, `pat`, `pat_param`,
`path`, `stmt`, `tt`, `ty`, `vis`), repeated with `*`, `+` or `?`, one
repetition inside another, with a separator or without. What may follow a
fragment is checked when the macro is defined. An expression that was matched
stays one expression wherever it is written, so `$n * 6` given `4 + 1` is
five times six. A macro can call itself, 128 deep unless the crate says
otherwise with `#![recursion_limit = "..."]`; it can define another macro;
and it can hand what it matched to a third, which then gets one whole
expression or type and not the tokens it was written with. Names are kept
apart as rustc keeps them: a variable or a label that a macro writes is the
macro's own, so the `rest` of `longest!` is not the `rest` of `main`, and the
program above prints `15 4` on its last line.

A call that fits no rule, or fits in two ways, a repetition whose variables
do not line up, a macro that never stops calling itself: each is refused in
rustc's words, at the place rustc points at. Of a call that fits in two ways
rustc names the fragments it could not choose between, each of them once,
and counts what else there was to choose: clrust names and counts the same.

```
rust> longest!(15; 5)
error: no rules expected `;`
  --> 1:12
   |
 1 | longest!(15; 5)
   |            ^
```

A macro whose own rules are wrong is refused where it is defined, and all
that is wrong with it is said at once, as rustc says it: a fragment with no
kind, or with a kind that there is none of; a repetition with no `*`, `+` or
`?` after it; a fragment that cannot be told from what follows it; one name
for two fragments; a repetition that can match nothing. After some of these
rustc still makes what it can of the macro, and goes on to look at its
calls. After the rest it makes nothing of the macro, and a call of it says
no more. clrust does the same with each.

A `$name` in what a rule writes that its pattern has no fragment by is
written as it stands, a `$` and a word, and what is said of that is said when
the macro is called. So what is wrong in what a macro wrote is one mistake
for each call of the macro, as it is for rustc, and each says which call it
was:

```
rust> macro_rules! tripled { ($n:expr) => { $n * $thre }; }
; macro_rules! tripled
rust> tripled!(4)
error: cannot find macro parameter `$thre` in this scope
  --> 1:44
   |
 1 | macro_rules! tripled { ($n:expr) => { $n * $thre }; }
   |                                            ^
   |
 1 | tripled!(4)
   | - in this macro invocation
```

Where the call was itself written by a macro, the call of that one is shown
after it, and so on out to the program's own text: each of them if there are
no more than three, and otherwise the first and the last, with how many are
between. A macro that calls itself does so at one place, and that is shown
once. The same goes for what is found later in what a macro wrote: a name
that nothing is known by, types that do not fit, a value that was moved, a
borrow that is in the way. Only what goes wrong as the macro writes, a
repetition whose variables do not line up, is said of the macro itself, and
once.

What a macro matched and wrote is the caller's still, and what is wrong with
it is said where the caller wrote it: but not always. A word matched as
`$name:ident`, or a lifetime, is there because the `$name` is, so what cannot
be read of it is said of the `$name`, which calls it `identifier` or
`lifetime` as rustc does; the name that nothing is known by is still the
caller's. A token tree (`tt`) is left where it is the first time that a
`$name` writes it. The second time, written by a macro that the first macro
handed it to, or by a macro that calls itself, rustc has it stand where
that `$name` is from then on, for everything: there the parser says what it
cannot read, and there a name that nothing is known by, types that do not
fit and a move are found. It is the caller's token for all that and no
macro's, so no call is shown, and what cannot be read there in two calls, or
a name there that nothing is known by, is one mistake. Only `$($name)*` and
`$($name)+`, with nothing else in the brackets, hand a run of tokens on
untouched. clrust keeps the same books.

The name of a macro and its `!` are to be followed by brackets, wherever a
call can stand, and where they are not rustc's words for it are said of what
stands there: `expected one of` the three brackets. A macro is given no
types, as a function can be (`generic arguments in macro path`), and none is
defined among what an `impl` or a trait holds. `macro_rules` and a word,
where an item or a statement was to begin, are a definition that lacks its
`!`, and are told so.

Where an item was to begin and a name stands there, with no `fn`, `struct`
or `enum` before it, rustc looks at what follows the name to see what was
meant, and so does clrust. A name with `(`, `{` or `<` after it is an item
whose first word was left out. Parentheses and a body are a function, or a
method if `self` comes first in them; braces with a `name:` in them are a
struct, with anything else an enum, and with nothing it could be either.
Any other name can only begin the path of a macro that is called, and what
is said of it is that a `!` or a `::` was expected. A `pub` and one bare name
are no item at all: `visibility` that `is not followed by an item`.

```
rust> mod yard { crane() {} }
error: missing `fn` for function definition
  --> 1:12
   |
 1 | mod yard { crane() {} }
   |            ^
rust> mod yard { pub derrick { reach: u32 } }
error: missing `struct` for struct definition
  --> 1:12
   |
 1 | mod yard { pub derrick { reach: u32 } }
   |            ^
```

It is the same in a module, in an `impl` and in a trait, in what a macro
matched as an `item`, and in what a macro wrote. There two things more can
be said. What a macro wrote may stop where more was to come, and rustc's
word for that is an expansion that `ends with an incomplete expression`. And
what a macro wrote after its items that begins no item is left unread, with
the first token of it named:

```
rust> macro_rules! laid { ($($keel:tt)*) => { $($keel)* }; }
; macro_rules! laid
rust> mod slip { laid!(crane); }
error: macro expansion ends with an incomplete expression: expected one of `!` or `::`
  --> 1:23
   |
 1 | mod slip { laid!(crane); }
   |                       ^
rust> mod slip { laid!(fn launch() {} 7); }
error: macro expansion ignores `7` and any tokens following
  --> 1:33
   |
 1 | mod slip { laid!(fn launch() {} 7); }
   |                                 ^
```

A path that a macro matched as `$way:path` is the path of a macro too, where
an item was to begin, and it is all of the path: so only the `!` can come
next, and that is what is said of whatever does. Types in such a path are
said first (`unexpected generic arguments in path`), and the reading goes
on.

Where a statement begins, `$way!(...)` calls the macro that such a path
names, whatever comes after the call: a method, an operator, the end of the
block. Anywhere else in an expression the path is whole, as an expression
that was matched is, and a `!` after it calls nothing: rustc has it so, and
clrust with it. A name that was matched as `$way:ident` is the name of a
macro wherever a call can stand.

A macro takes no `pub`: not where it is called (`can't qualify macro
invocation with` it), and not where it is defined (`can't qualify
macro_rules invocation`). rustc says so and reads on, and so does clrust.
The call is made and the macro is defined all the same, and what was said of
the `pub` is said with whatever else is wrong, also where the reading stops
at something later.

Where statements are, the call of a macro is no item, and nor is anything
but an item: so a `pub` there with no item after it is a visibility that `is
not followed by an item`. rustc says that and reads on from there, for an
expression. So the call of a macro is made, a `let` is told that it is no
expression and is read all the same, and its variable is there for what
comes after. Only a bare `pub` in front of a name that has `(`, `{` or `<`
after it is an item whose first word was left out, as it is among items.

```
rust> mod slip { pub laid!(fn launch() -> u32 { 7 }); }
error: can't qualify macro invocation with `pub`
  --> 1:12
   |
 1 | mod slip { pub laid!(fn launch() -> u32 { 7 }); }
   |            ^
rust> fn rigged() -> u32 { pub(crate) let spars = 3; spars }
error: visibility `pub(crate)` is not followed by an item
  --> 1:22
   |
 1 | fn rigged() -> u32 { pub(crate) let spars = 3; spars }
   |                      ^

error: expected expression, found `let` statement
  --> 1:33
   |
 1 | fn rigged() -> u32 { pub(crate) let spars = 3; spars }
   |                                 ^
```

A macro that takes a `$reach:vis` may be given nothing for it, and then
what it writes as `$reach` is not there: among items an item comes next, or
the end of what was written, and where statements are an item or an
expression. But what a macro matched as an `item` is no item after a
`$reach`, whatever that matched: rustc has read who may name an item by
then, and wants the item written out. Among items it is left unread, and
where statements are it is no expression.

A macro is known from the line that defines it to the end of the block or
the module it is defined in, and so in every module that is declared below
that line, whichever file the module is in. `#[macro_use]` on a `mod` leaves
the module's macros to what comes after it. `#[macro_export]` makes a macro
the crate's: `crate::name!` calls it from anywhere, from above its definition
and from another file, and `$crate` in what a macro writes is the crate. An
exported macro that a `#[cfg]` leaves out is not there. One that another
macro wrote is called by its bare name: rustc will not have it called by the
crate's path, and says so, and so does clrust.

A `use` makes an item of a macro, which is then found as a function is: by a
path, from above its definition, or brought by a `use` elsewhere, under
another name if it is given one.

```rust
fn main() {
    use rig::knots as speed;
    println!("{} {}", rig::knots!(3), speed!(4));
}

mod rig {
    macro_rules! knots {
        ($fathoms:expr) => {
            $fathoms * 2
        };
    }
    pub(crate) use knots;
}
```

```
6 8
```

The path may begin with `self`, `super` or `crate`, as a function's may:

```rust
mod scales {
    macro_rules! weigh {
        ($sacks:expr) => {
            $sacks.len() * 12
        };
    }
    pub(crate) use weigh;
    pub(crate) use weigh as heft;
}

mod store {
    pub mod loft {
        pub fn sacks() -> usize {
            super::super::scales::weigh!(["oats", "rye"])
        }
    }
}

use scales::heft;

fn main() {
    println!("{} {}", store::loft::sacks(), heft!(["barley"]));
}
```

```
24 12
```

A macro that is exported is there for [another crate](crates.md) as well. With
`#[macro_export(local_inner_macros)]` the macros that it calls are looked for
in its own crate, without a `$crate::` before each. Where a `use` has given a
crate another name, or has led to one through another, `use hull::rig;`, its
macros are called by that, `rig::knots!(3)`. That is not so of `std` itself:
after `use std::{self as base}` there is no `base::writeln!`. One of the
library's can be given another name by its path, `use std::vec as row;`.

A doc comment is an attribute to a macro, as it is in Rust: `/// One.` matches
`#[doc = $note:literal]`. And `stringify!` and `concat!` are text wherever
text can be, in a pattern too.

```rust
macro_rules! signals {
    ($(#[doc = $note:literal] $name:ident = $code:literal;)+) => {
        $(
            #[doc = $note]
            #[derive(Debug)]
            struct $name;
        )+

        fn read(text: &str) -> String {
            match text {
                $(concat!("signal ", $code) => format!("{:?}:{}", $name, $note),)+
                _ => format!("{text}?"),
            }
        }
    };
}

signals! {
    /// I am altering my course to starboard.
    Starboard = "E";
    /// I am operating astern propulsion.
    Astern = "S";
}

fn main() {
    println!(
        "{}\n{}\n{}",
        read("signal S"),
        read("signal E"),
        read("signal Q")
    );
}
```

```
Astern: I am operating astern propulsion.
Starboard: I am altering my course to starboard.
signal Q?
```

`println!`, `format!`, `vec!`, `assert!`, `matches!` and the others of the
standard library's that are known here are not written in Rust: the compiler
knows what each means. They can be called by the library's path as well,
`std::println!` or `::core::assert!`, which is how a careful macro calls
them: that is the library's own, whatever the program has defined by the
same name. `line!`, `column!`, `file!` and `module_path!` say where the call
is written, and in what a macro wrote that is where the macro was called.
`stringify!` and `concat!` make their strings as rustc makes them, `env!` and
`option_env!` give what a variable of the environment is when the program is
compiled, which for `bin/clrust FILE.rs` is when it is run, and
`compile_error!` is an error that says what it was given. Where it stands
among the items of a module it leaves that module's names in doubt, as it
does for rustc: an item in its place might have been what a name means, so
nothing is said of a name there that cannot be found.

A failed `assert!` says its condition as rustc says it: the expression as
rustc prints one, which is not always as it was written, and over several
lines where it is long. `dbg!` says what it was given as `stringify!` does,
which is as it was written but for the spaces. One of these macros that is
called with braces, `println! { "one" }`, is a statement by itself, and
needs no `;` after it.

Lisp can ask what a macro writes, with its own two names for the question:

```lisp
(rust:rust "macro_rules! fathoms { ($n:expr) => { $n * 6 }; }
            macro_rules! sounding { ($n:expr) => { fathoms!($n + 1) }; }")

(rust:macroexpand-1 "sounding!(4)")    ; => "fathoms!(4 + 1)", T
(rust:macroexpand "sounding!(4)")      ; => "(4 + 1) * 6", T
(rust:macroexpand-1 "4 + 1")           ; => "4 + 1", NIL
(rust:eval "sounding!(4)")             ; => 30
```

`rust:macroexpand-1` is one step, and `rust:macroexpand` goes on for as long
as what was written is itself one call of a macro, as Lisp's do. The second
value says whether there was a macro to call. What comes back is Rust: the
macro's tokens, laid out by a printer of clrust's own, with parentheses
around a matched expression where it would read otherwise without them. For
a macro that was written in Lisp with `rust:define-rust-macro` it is the
syntax tree that the macro returned. A `macro_rules!` macro is found before
one of those by the same name, and before the compiler's own.

At the prompt a `macro_rules!` stays, as any definition does, and `:env`
lists it. `:macroexpand-1 sounding!(4)` and `:macroexpand sounding!(4)`
print what the two functions return. In Emacs `C-c M-m` shows what the call
around the cursor writes, in a buffer of its own, and `C-u C-c M-m` goes all
the way. Nothing has to be compiled first: the buffer is read as it stands,
its modules' files with it, and the macros that count are those known where
the call is written.

---

[The other reference pages](README.md) · [Known gaps](../known-gaps.md) · [All the documentation](../README.md)
