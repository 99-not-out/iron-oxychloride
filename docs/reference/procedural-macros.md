# A procedural macro is a function that the compiler calls

A `#[derive(..)]` that is not the library's own, an attribute that changes
what it stands on, a `name!(..)` that no `macro_rules!` wrote: in Rust each is
a function from tokens to tokens, in a crate of its own. So it is here. The
crate is compiled as any other is, its macros are then Lisp functions, and the
compiler calls them where it meets their names.

`watch/scribe/` is such a crate. Its `Cargo.toml` says so, with `proc-macro =
true` under `[lib]`.

```rust
use proc_macro::{Spacing, TokenStream, TokenTree};

/// The fields of a struct, each with its name.
#[proc_macro_derive(Entries)]
pub fn entries(input: TokenStream) -> TokenStream {
    let item: Vec<TokenTree> = input.into_iter().collect();
    let [_, name, TokenTree::Group(body)] = &item[..] else {
        panic!("only a plain struct with named fields has entries");
    };
    let mut pairs = String::new();
    let fields: Vec<TokenTree> = body.stream().into_iter().collect();
    for two in fields.windows(2) {
        if let [TokenTree::Ident(field), TokenTree::Punct(colon)] = two {
            if colon.as_char() == ':' && colon.spacing() == Spacing::Alone {
                pairs += &format!("({:?}, self.{field}.to_string()),", field.to_string());
            }
        }
    }
    format!(
        "impl {name} {{
            fn entries(&self) -> Vec<(&'static str, String)> {{ vec![{pairs}] }}
        }}"
    )
    .parse()
    .unwrap()
}
```

And `watch/` has `scribe = { path = "scribe" }` among its dependencies:

```rust
use scribe::Entries;

#[derive(Entries)]
struct Watch {
    officer: String,
    bells: u8,
    heading: f32,
}

fn main() {
    let watch = Watch { officer: "Aune".to_string(), bells: 6, heading: 112.5 };
    for (name, value) in watch.entries() {
        println!("{name:>8} {value}");
    }
}
```

```
$ bin/clrust run watch
 officer Aune
   bells 6
 heading 112.5
```

What the macro wrote is compiled as if it had been written there. `clrust
expand watch` has it among the rest:

```lisp
(defun watch.entries (self)
  "fn Watch::entries(&self) -> Vec<(&str, String)>"
  (declare (type watch self))
  (with-rust-floats
    (vec (vector "officer" (to-string (watch-officer self)))
         (vector "bells" (fmt "~D" (watch-bells self)))
         (vector "heading" (fmt "~A" (display-float (watch-heading self)))))))
```

## What a macro is given

All three kinds are here: `#[proc_macro_derive(Name, attributes(..))]`,
`#[proc_macro_attribute]` and `#[proc_macro]`. They are found as anything else
of a crate is, by a `use`, by a path, or under another name, and a crate can
hand on those of another with a `pub use`. One that is called can stand for an
expression, statements, items, a type or a pattern.

A variable that a macro writes with `Span::mixed_site()` is its own, as one is
that a `macro_rules!` writes, and with `Span::call_site()` it is the caller's.
While a macro runs, `CARGO_MANIFEST_DIR`, `CARGO_PKG_NAME` and the others are
in its environment, and are those of the package that is being compiled.

A derive is given the item with its attributes, but for the derives that came
before it, and the fields that a `#[cfg]` leaves out are gone. An attribute is
given what is in its brackets, and the item without that attribute. Several on
one item run in the order they are written in. A `macro_rules!` that writes an
item with a derive on it, and a derive that writes a call of a macro, both
work.

The crate `proc_macro` is clrust's own, written in Rust:
`src/library/proc_macro.rs`. It has the types that Rust's has, `TokenStream`,
`TokenTree`, `Group`, `Ident`, `Punct`, `Literal`, `Span`, and what can be
done with them outside a nightly compiler. As with Rust's, a crate that is no
macro crate can use it with `extern crate proc_macro;`.

## When something is wrong

A `Span` is a place in the source. What is wrong with what a macro wrote is
said at the token whose span it has, which for a good macro is the field that
it is about, and otherwise at the macro's name where it was called. That goes
for a `compile_error!` that a macro writes, as most do that have something to
say. A macro that panics is an error of the program:

```
rust> :lisp (rust:load-crate "watch/scribe/")
#<PACKAGE "RUST.SCRIBE">
rust> #[derive(scribe::Entries)] struct Pair<T> { left: T, right: T }
error: proc-macro derive panicked
  --> 1:10
   |
 1 | #[derive(scribe::Entries)] struct Pair<T> { left: T, right: T }
   |          ^
   = help: message: only a plain struct with named fields has entries
```

## A macro runs as you

It is somebody's code, and it runs while your program is compiled, with all
that you may do: read your files, start a program, open a connection. That is
so for rustc too. It is so for every way there is to have a program compiled,
`clrust expand` among them, which runs nothing of the program itself.

## From Lisp

`rust:load-crate` loads a macro crate as it does another, and Rust that is
compiled from Lisp, or entered at the prompt, may use its macros from then on.

```lisp
(rust:load-crate "watch/scribe/")      ; => #<PACKAGE "RUST.SCRIBE">
(rust:eval "#[derive(scribe::Entries)] struct Buoy { light: char, period: u8 }")
(rust:eval "Buoy { light: 'G', period: 5 }.entries()")
                                       ; => #(#("light" "G") #("period" "5"))
```

The macro is the function `rust.scribe:entries`. So `(trace
rust.scribe:entries)` shows what it is given and what it gives back at each
derive, and a macro that is at fault can be defined again while the program
that uses it stays loaded.

To write a macro for clrust alone there is a shorter way: [one in
Lisp](../lisp-interop.md#macros-written-in-lisp) is handed the syntax tree and
not its tokens, and needs no crate.

## The crates that are written with these

Nearly every published macro crate stands on `syn`, `quote` and
`proc-macro2`. These compile as they are published, with their [build
scripts](crates.md#build-scripts), and so do two of the best known crates that
need them:

```rust
use serde::{Deserialize, Serialize};
use thiserror::Error;
```

With `serde` 1.0.229 and `thiserror` 2.0.21 from crates.io, three programs with
derives of every kind were built by cargo and by clrust, and print the same,
line by line: structs and enums that are read, written, renamed, flattened,
tagged and defaulted, and errors with sources. Other macro crates have not been
tried.

They take time, once. The program with `#[derive(Error)]` takes 10 seconds when it
is first run, and the one with `#[derive(Serialize, Deserialize)]` 20: nearly all
of it goes into `syn`, the derive and `serde` itself. Those are
[kept](crates.md#what-is-kept-between-runs), and after that the one takes 0.3
seconds and the other 1.5.

## What is different

- **A macro crate has the same features as the program has of it.** cargo
  works out the features of a crate that both need once for each of them.
- **What is shown of tokens is laid out otherwise.** A doc comment is printed
  as `#[doc = "..."]`, and long text is not broken into lines.
- **The library's own derives come first.** One that stands before an attribute
  that changes the struct is of the struct as it is afterwards. rustc has it of
  the struct as it was, and then says that the two do not fit.

---

[The other reference pages](README.md) · [Known gaps](../known-gaps.md) · [All the documentation](../README.md)
