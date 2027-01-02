# `#[cfg]` is answered by Lisp

`#[cfg]` is a question, and the Lisp that compiles the Rust is what answers
it. So Lisp can change the answer, for one compilation or for all of them.

```rust
#[cfg(feature = "metric")]
fn unit() -> &'static str { "m" }

#[cfg(not(feature = "metric"))]
fn unit() -> &'static str { "ft" }

fn sounding(depth: u32) -> String {
    format!("{} {}, {}", depth, unit(), if cfg!(unix) { "on Unix" } else { "elsewhere" })
}
```

`#[cfg(...)]`, `#[cfg_attr(...)]` and `cfg!(...)` are answered while the Rust
is being compiled, from the list `rust:*cfg*`:

```lisp
rust:*cfg*
;; => ("unix" ("target_family" . "unix") ("target_os" . "macos")
;;     ("target_arch" . "aarch64") ("target_vendor" . "apple") ("target_env" . "")
;;     ("target_pointer_width" . "64") ("target_endian" . "little")
;;     ("panic" . "unwind") ("target_has_atomic" . "8") ("target_has_atomic" . "16")
;;     ("target_has_atomic" . "32") ("target_has_atomic" . "64")
;;     ("target_has_atomic" . "128") ("target_has_atomic" . "ptr"))

(rust:load "units.rs")
(sounding 12)                          ; => "12 ft, on Unix"

(let ((rust:*cfg* (cons '("feature" . "metric") rust:*cfg*)))
  (rust:load "units.rs"))
(sounding 12)                          ; => "12 m, on Unix"
```

A string in the list is a name that is set, `unix`; a pair is a name with a
value, `target_os = "macos"`. The list starts out describing the machine this
Lisp runs on, worked out from `*features*`; the tests compare it with what
`rustc --print cfg` says. Nothing else is set: `test` is not, so a
`#[cfg(test)]` module is left out, as it is by rustc outside `cargo test`
([`clrust test` sets it](tests.md)), and
no `feature` is until you add one. `debug_assertions` is the one name that is
not in the list. It is `rust:*overflow-checks*`, so `--release` turns it off,
as `rustc -O` does.

`rust:load`, `rust:eval` and the prompt ask the list when they are called.
`rust:rust` is a macro, so it asks when its form is compiled: bind
`rust:*cfg*` around `compile-file`, not around the form.

A `#[cfg]` may stand before an item, a member of an impl or a trait, a field, a
variant, a match arm, a statement, a parameter of a function, and an element of
a call's arguments, of an array, of a tuple or of a `vec!`.

An item, a member or a statement that a `#[cfg]` leaves out is skipped by its
brackets, without being parsed. It only has to be Rust as far as its tokens
go, so a file can carry a module, a `union`, or inline assembly for another
machine, as long as the condition on it does not hold here. A field, a
variant or a match arm that is left out is parsed before it is dropped, so it
has to be Rust that clrust knows: a field of type `*mut u8` is still an error.

## One of several: `cfg_select!`

`cfg_select!` asks the same list, and writes the first of its arms whose
condition holds. It can stand wherever a macro can: for items, for the members
of an impl, for statements, for an expression, a type or a pattern.

```rust
cfg_select! {
    feature = "metric" => {
        fn draught(feet: f64) -> f64 { feet * 0.3048 }
    }
    _ => {
        fn draught(feet: f64) -> f64 { feet }
    }
}

fn marked(feet: f64) -> String {
    format!("{:.1} {}", draught(feet), cfg_select! { feature = "metric" => "m", _ => "ft" })
}
```

```lisp
(rust:load "paint.rs")
(marked 12d0)                          ; => "12.0 ft"

(let ((rust:*cfg* (cons '("feature" . "metric") rust:*cfg*)))
  (rust:load "paint.rs"))
(marked 12d0)                          ; => "3.7 m"
```

Where no arm holds, that is an error, as it is for rustc. What stands in an arm
that is not taken is skipped, and never said to be wrong; rustc reads it, and
says so if it is not Rust.

---

[The other reference pages](README.md) · [Known gaps](../known-gaps.md) · [All the documentation](../README.md)
