# A `HashMap` is a Lisp hash table

A `HashMap` or a `HashSet` is a Lisp hash table: Lisp reads what Rust put in
with `gethash`, and Rust finds what Lisp put in.

```rust
use std::collections::{HashMap, HashSet};

fn stow(hold: &mut HashMap<String, u32>, cargo: &str, tons: u32) -> u32 {
    let aboard = hold.entry(cargo.to_string()).or_insert(0);
    *aboard += tons;
    *aboard
}

fn heaviest(hold: &HashMap<String, u32>) -> Option<&String> {
    hold.iter().max_by_key(|(_, tons)| **tons).map(|(cargo, _)| cargo)
}

fn ports(calls: &[(&str, &str)]) -> HashSet<String> {
    calls.iter().map(|(_, port)| port.to_string()).collect()
}
```

```lisp
(let ((hold (rust:make-hash-map)))          ; or a table that Rust made
  (stow hold "coal" 40)                     ; => 40
  (stow hold "coal" 15)                     ; => 55
  (setf (gethash "salt" hold) 7)            ; Lisp puts one in
  (heaviest hold))                          ; => #S(CLRUST:SOME :VALUE "coal")

(let ((seen (ports (vector (vector "brig" "Leith") (vector "yawl" "Hull")
                           (vector "ketch" "Leith")))))
  (list (hash-table-count seen) (gethash "Hull" seen)))   ; => (2 "Hull")
```

A `HashMap` is a hash table whose test is Rust's `==`. A `String` key is found
by any string with the same characters, and a key that is a struct by a struct
whose fields are equal. `gethash`, `remhash`, `maphash` and
`hash-table-count` work on it. Where the keys are strings, numbers or
characters, an `equal` hash table that Lisp has already will do in its place.
A `HashSet` is a table that holds each element under itself.

What follows from this:

- **Entries come out in the order they went in**, until one is removed.
  rustc's order is a different one each time a program runs. A program must
  not count on either, and the tests sort before they print.
- **A set is known by how it was made**, not by what is in it:
  `(rust:make-hash-set)`, where a map is `(rust:make-hash-map)`. That is how
  the two are told apart when one is cloned or dropped, since a map may hold
  a value under itself too.
- **`#[derive(Hash)]` hashes every field**, as a derived `==` compares every
  field. An `impl Hash` written by hand is refused: `Hasher`, `DefaultHasher`
  and `BuildHasher` are not there.

---

[The other reference pages](README.md) · [Known gaps](../known-gaps.md) · [All the documentation](../README.md)
