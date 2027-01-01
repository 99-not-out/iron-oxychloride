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
  (heaviest hold))                          ; => #S(RUST:SOME :VALUE "coal")

(let ((seen (ports (vector (vector "brig" "Leith") (vector "yawl" "Hull")
                           (vector "ketch" "Leith")))))
  (list (hash-table-count seen) (gethash "Hull" seen)))   ; => (2 "Hull")
```

A `HashMap` is a hash table whose test is the `==` of the type of its keys,
and whose hash function is that type's `hash`. A `String` key is found by any
string with the same characters, and a key that is a struct by a struct that
its `==` calls equal: one whose fields are equal, where the `==` is derived.
`gethash`, `remhash`, `maphash` and `hash-table-count` work on it. Where the
keys are strings, numbers or characters, an `equal` hash table that Lisp has
already will do in its place. A `HashSet` is a table that holds each element
under itself.

What follows from this:

- **Entries come out in the order they went in**, until one is removed.
  rustc's order is a different one each time a program runs. A program must
  not count on either, and the tests sort before they print.
- **A set is known by how it was made**, not by what is in it:
  `(rust:make-hash-set)`, where a map is `(rust:make-hash-map)`. That is how
  the two are told apart when one is cloned or dropped, since a map may hold
  a value under itself too.
- **A table keeps the `==` and the `hash` that it was made with.** At the
  prompt, a table that was made before the `impl Hash` of its keys was
  entered again goes on finding them by the old one, and a table made
  afterwards by the new.
- **A key is found by what it lends.** A map with keys `Rc<Plot>` or
  `Box<Plot>` is asked with a `&Plot`, one with `String` keys with a `&str`,
  one with `Vec<u8>` keys with a `&[u8]`, and one with `PathBuf` keys with a
  `&Path`. A key type with an `impl Borrow` of its own is asked for by what
  that lends, and its `==` and `hash` (or its order, in a `BTreeMap`) are those
  of what is lent.

## An entry is one of two

`map.entry(key)` gives an `Entry`, which is an enum: `Occupied` where the key
is there, `Vacant` where it is not. A `match` takes it apart, and what each
holds can put a value in, change it or take it out, without looking the key up
again in the program's text. A `BTreeMap` has an `Entry` of its own, in
`std::collections::btree_map`.

```rust
use std::collections::hash_map::Entry;
use std::collections::HashMap;

fn berth(quay: &mut HashMap<u32, String>, at: u32, ship: &str) -> String {
    match quay.entry(at) {
        Entry::Vacant(free) => {
            free.insert(ship.to_string());
            format!("{ship} lies at {at}")
        }
        Entry::Occupied(taken) if taken.get() == ship => {
            taken.remove();
            format!("{ship} sails, and {at} is free")
        }
        Entry::Occupied(mut taken) => {
            let before = taken.insert(ship.to_string());
            format!("{ship} lies at {at}, where {before} was")
        }
    }
}

fn main() {
    let mut quay = HashMap::new();
    println!("{}", berth(&mut quay, 4, "Osprey"));
    println!("{}", berth(&mut quay, 4, "Petrel"));
    println!("{}", berth(&mut quay, 4, "Petrel"));
    quay.insert(5, "Tern".to_string());
    println!("{:?}", quay.entry(4));
    println!("{:?}", quay.entry(5));
}
```

```
Osprey lies at 4
Petrel lies at 4, where Osprey was
Petrel sails, and 4 is free
Entry(VacantEntry(4))
Entry(OccupiedEntry { key: 5, value: "Tern", .. })
```

`or_insert`, `or_insert_with`, `or_default`, `and_modify` and `insert_entry`
are there as well, and are what most programs need.

## Hashing

`Hash` is a trait like the others: derived, or written by hand. What it is
handed is a `Hasher`: `DefaultHasher`, or [one of the
program's](#a-hasher-of-the-programs).

```rust
use std::collections::hash_map::DefaultHasher;
use std::collections::HashMap;
use std::hash::{Hash, Hasher};

// A call sign is the same ship in capitals or without.
#[derive(Debug, Clone)]
struct CallSign(String);

impl PartialEq for CallSign {
    fn eq(&self, other: &CallSign) -> bool {
        self.0.eq_ignore_ascii_case(&other.0)
    }
}

impl Eq for CallSign {}

impl Hash for CallSign {
    fn hash<H: Hasher>(&self, state: &mut H) {
        for byte in self.0.bytes() {
            state.write_u8(byte.to_ascii_lowercase());
        }
    }
}

#[derive(Debug, PartialEq, Eq, Hash)]
struct Berth {
    quay: u8,
    held_by: CallSign,
}

fn number<T: Hash>(value: &T) -> u64 {
    let mut hasher = DefaultHasher::new();
    value.hash(&mut hasher);
    hasher.finish()
}

fn sign(letters: &str) -> CallSign {
    CallSign(letters.to_string())
}

fn main() {
    println!("{}", number(&sign("GBTT")) == number(&sign("gbtt")));
    println!("{}", number(&"GBTT"));
    println!("{}", number(&Berth { quay: 4, held_by: sign("gbtt") }));

    let mut tonnage: HashMap<CallSign, u32> = HashMap::new();
    tonnage.insert(sign("GBTT"), 70_000);
    *tonnage.entry(sign("gbtt")).or_insert(0) += 327;
    println!("{:?}", tonnage);
}
```

```
true
4529852499759203036
3099457191509710340
{CallSign("GBTT"): 70327}
```

Those two numbers are the ones that rustc prints. `DefaultHasher::new()` is
SipHash-1-3 with a key of nothing, in Rust and here, and each type feeds it
what it feeds it in Rust: an integer its bytes, text its bytes and one more,
a `Vec` its length and then each element, an `Option` a number for the
variant and then what it holds, a derived struct its fields in order, and a
derived enum the number of the variant first, at the width that its `#[repr]`
names. So a program can print a hash, keep one in a file, or share work out
by one, and agree with the same program built by rustc. (Rust promises the
numbers of no version to the next; these are rustc 1.100.1's, on a machine of
64 bits that puts the low byte first.)

A hasher has `finish`, `write`, and a `write_` for each kind of integer. It
is handed on as a `&mut H` where `H: Hasher`, as a `&mut impl Hasher`, as a
`&mut dyn Hasher` or in a `Box<dyn Hasher>`, and `{:?}` shows it as rustc
does.

`#[derive(Hash)]` writes a function of the type, `BERTH.HASH.HASH`, which
calls the one that the program wrote for the field. A map with such keys is
made with the two functions of the type:

```lisp
(defun berth.hash.hash (self state)
  (declare (ignorable self state))
  (hasher-feed state (berth-quay self) :u8)
  (call-sign.hash.hash<dyn<hasher>> (berth-held-by self) state)
  nil)

(make-hash-map 0 #'call-sign.partial-eq.eq #'call-sign.hash.hash<dyn<hasher>>)
```

The function takes any hasher: `hasher-feed` hashes by itself where that is a
`DefaultHasher`, and calls the program's `write_u8`, or its `write`, where it
is one of the program's.

### A hasher of the program's

A map hashes with the hasher that its type names, which is `RandomState`'s
unless it says another:

```rust
use std::collections::HashMap;
use std::hash::{BuildHasherDefault, Hasher};

/// It adds up the bytes that it is fed.
#[derive(Default)]
struct Sum(u64);

impl Hasher for Sum {
    fn finish(&self) -> u64 {
        self.0
    }
    fn write(&mut self, bytes: &[u8]) {
        self.0 += bytes.iter().map(|&byte| u64::from(byte)).sum::<u64>();
    }
}

type Quick<V> = HashMap<u16, V, BuildHasherDefault<Sum>>;

fn main() {
    let mut berths: Quick<&str> = HashMap::default();
    berths.insert(4, "Tern");
    berths.insert(7, "Knot");
    println!("{:?} {:?}", berths.get(&7), berths.get(&9));
}
```

```
Some("Knot") None
```

`with_hasher`, `with_capacity_and_hasher`, `hasher` and `hash_one` are there,
and so are `BuildHasher` for a type of the program's, and a `HashSet<T, S>`.
What such a hasher is fed is what rustc feeds it, call by call. In Lisp the
map is still a hash table. Two things are not Rust's: `RandomState` gives the
same numbers in every run, and [a map keeps the order that its keys were put
in](../known-gaps.md#the-standard-library), whatever hasher it has.
([0031](../adr/0031-a-map-hashes-with-the-hasher-that-its-type-names.md))

### Such a table from Lisp

From Lisp such a table is a hash table like any other, and finds a key as
Rust does. So does one that Lisp made, for a key that is a struct: a struct
is asked for the `==` and the `hash` of its type. (A variant without fields
is a keyword, and a table that Lisp made
[finds it by the keyword alone](../known-gaps.md#from-lisp).)

```rust
fn fleet() -> HashMap<CallSign, u32> {
    HashMap::from([(CallSign(String::from("GBTT")), 70_327)])
}

fn tons(fleet: &HashMap<CallSign, u32>, letters: &str) -> Option<u32> {
    fleet.get(&CallSign(letters.to_string())).copied()
}
```

```lisp
(let ((fleet (fleet)))                                   ; a table that Rust made
  (gethash (make-call-sign "gbtt") fleet)                ; => 70327, T
  (setf (gethash (make-call-sign "MGDK4") fleet) 109000)
  (tons fleet "mgdk4"))                                  ; => #S(RUST:SOME :VALUE 109000)

(let ((mine (rust:make-hash-map)))                       ; one that Lisp made
  (setf (gethash (make-call-sign "GBTT") mine) 1)
  (tons mine "Gbtt"))                                    ; => #S(RUST:SOME :VALUE 1)
```

[Known gaps](../known-gaps.md#the-standard-library) has
the types whose hash is a number of clrust's own.

---

[The other reference pages](README.md) · [Known gaps](../known-gaps.md) · [All the documentation](../README.md)
