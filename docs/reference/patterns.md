# A `match` is a `cond`

A pattern is a question and some names. A `match` becomes a Lisp `cond` with
a clause for each arm: the clause asks what the arm's pattern asks, and
binds what the pattern names. An `if let`, a `while let` and a `let ... else`
are the same with one arm, and a pattern in a `let`, a parameter or a `for`
only binds.

```rust
enum Signal {
    Flag(char),
    Lamp { flashes: u32, long: bool },
    Silence,
}

const NOON: u32 = 12;

fn meaning(signal: &Signal) -> String {
    match signal {
        Signal::Flag('q') => String::from("all well aboard"),
        Signal::Flag(letter) => format!("flag {letter}"),
        Signal::Lamp { flashes: 1..=3, long: false } => String::from("short"),
        Signal::Lamp { flashes, .. } => format!("{flashes} flashes"),
        Signal::Silence => String::from("nothing"),
    }
}

fn watch(hour: u32) -> &'static str {
    match hour {
        NOON => "noon",
        0..=3 | 20..=23 => "dark",
        early @ 4..=11 if early % 2 == 0 => "forenoon, even",
        _ => "day",
    }
}

fn ends(row: &[u32]) -> (u32, usize) {
    match row {
        [] => (0, 0),
        [only] => (*only, 0),
        [first, rest @ ..] => (*first, rest.len()),
    }
}

fn main() {
    let seen = [Signal::Flag('q'), Signal::Flag('k'), Signal::Lamp { flashes: 2, long: false },
                Signal::Lamp { flashes: 5, long: true }, Signal::Silence];
    for signal in &seen {
        println!("{}", meaning(signal));
    }
    println!("{} {} {} {}", watch(12), watch(22), watch(6), watch(15));
    println!("{:?} {:?} {:?}", ends(&[]), ends(&[7]), ends(&[7, 8, 9]));
}
```

```
all well aboard
flag k
short
5 flashes
nothing
noon dark forenoon, even day
(0, 0) (7, 0) (7, 2)
```

`meaning` compiles to

```lisp
(defun meaning (signal)
  "fn meaning(signal: &Signal) -> String"
  (declare (type signal signal))
  (cond
   ((and (typep signal 'signal-flag) (char= (signal-flag-0 signal) #\q))
    (to-string "all well aboard"))
   ((typep signal 'signal-flag)
    (let ((letter (signal-flag-0 signal)))
      (fmt "flag ~A" letter)))
   ((and (typep signal 'signal-lamp) (<= 1 (signal-lamp-flashes signal) 3)
         (not (signal-lamp-long signal)))
    (to-string "short"))
   ((typep signal 'signal-lamp)
    (let ((flashes (signal-lamp-flashes signal)))
      (declare (type (unsigned-byte 32) flashes))
      (fmt "~D flashes" flashes)))
   (t (to-string "nothing"))))
```

and the last arm of `ends` to

```lisp
        (t
         (let ((first (aref row 0)) (rest (slice row 1 nil)))
           (declare (type (unsigned-byte 32) first))
           (vector first (length rest))))
```

- **Every kind of pattern is read.** A literal; a range, closed
  (`1..=3`), half open (`10..20`) or open at either end (`100..`, `..5`,
  `..=-1`); a constant,
  by its name, through a module (`limits::TOP`) or of a type
  (`Deck::PLANKS`); a name, and a name for what a pattern matched
  (`big @ 21..=39`); alternatives with `|`, anywhere in a pattern; a tuple, a
  struct with `..` for the fields that are not asked about, a variant; `&`
  and `&mut`, `ref` and `ref mut`; a slice or an array, with `..` for what
  lies between and `rest @ ..` to name it; a byte string, `b"GET"`, against a
  row of bytes; and `_`. An arm can ask more with `if`.
- **Whether the arms cover every case is checked as rustc checks it.** A
  `match` that leaves a case out is E0004, with the cases that rustc names,
  and a `let`, a parameter or a `for` whose pattern can fail is E0005:

  ```
  error[E0004]: non-exhaustive patterns: `&Signal::Flag('\0'..='p')`, `&Signal::Flag('r'..='\u{d7ff}')`, `&Signal::Flag('\u{e000}'..='\u{10ffff}')` and 2 more not covered
    --> gap.rs:8:11
     |
   8 |     match signal {
     |           ^
  ```

  That is `meaning` without its second and fourth arms.
- **A `match` that covers every case has no arm left over.** Its last arm is
  the `t` clause, as above. Only where the check could not be sure, which
  [known gaps](../known-gaps.md#patterns) says when, is a clause added that
  panics if nothing matched.
- **A constant in a pattern is compared with**, as `NOON` is in `watch`, by
  `rust-equal`. It counts towards the cases that are covered where its value
  can be read from its declaration.
- **A name is bound once.** One that a pattern binds twice is E0416, or
  E0415 among the parameters of a function, and one that is bound in one
  alternative and not in another is E0408.
- **The rest of a slice is a slice.** `rest @ ..` is a view of the row from
  there on, [lent as the row is](borrows.md): matched through a `&mut`, it
  can be written to, and so can the elements that the pattern names beside
  it. Of an array it is an array, `&mut [u8; 3]` out of a `&mut [u8; 4]`, and [a
  part of that one](../compiler-guide.md#an-array-that-is-a-part-of-a-row).

## Conditions with a `let` among them

An `if` or a `while` can ask several things, some of them patterns, joined
with `&&`. What a pattern names can be used by the conditions after it:

```rust
struct Light {
    name: &'static str,
    range: Option<u32>,
}

fn sighted(light: &Light, miles: u32) -> String {
    if let Some(range) = light.range
        && miles <= range
        && let [first, ..] = light.name.as_bytes()
    {
        format!("{} at {miles}", *first as char)
    } else {
        format!("no {}", light.name)
    }
}

fn main() {
    let lights = [
        Light { name: "Bishop Rock", range: Some(20) },
        Light { name: "Longships", range: Some(15) },
        Light { name: "Runnel Stone", range: None },
    ];
    for light in &lights {
        println!("{}", sighted(light, 18));
    }
    let mut log = vec![4, 7, 9, 2];
    while let Some(last) = log.pop()
        && last != 7
    {
        println!("{last}");
    }
    println!("{log:?}");
}
```

```
B at 18
no Longships
no Runnel Stone
2
9
[4]
```

rustc takes these in the 2024 edition only, and clrust, which has
[one edition](../compiler-guide.md#what-differs-from-rustc-and-cargo), always.
They are nested in Lisp, with a block to leave where there is an `else`, for
whichever of them it is that fails:

```lisp
(defun sighted (light miles)
  "fn sighted(light: &Light, miles: u32) -> String"
  (declare (type light light)
           (type (unsigned-byte 32) miles))
  (block |IF LET|
    (let ((m376 (light-range light)))
      (when (some-p m376)
        (let ((range (some-value m376)))
          (declare (type (unsigned-byte 32) range))
          (when (<= miles range)
            (let ((m380 (str-bytes (light-name light))))
              (when (>= (length m380) 1)
                (let ((first (aref m380 0)))
                  (declare (type (unsigned-byte 8) first))
                  (return-from |IF LET| (fmt "~A at ~D" (code-char first) miles)))))))))
    (fmt "no ~A" (light-name light))))
```

The `if` of a `match` arm can have them as well. Where one fails, the next arm is
asked:

```rust
use std::collections::HashMap;

enum Order {
    Steer(&'static str),
    Hold,
}

fn answer(order: &Order, marks: &HashMap<&str, u32>) -> String {
    match order {
        Order::Steer(mark) if let Some(bearing) = marks.get(mark) && *bearing < 360 => {
            format!("steering {bearing} for {mark}")
        }
        Order::Steer(mark) => format!("no bearing for {mark}"),
        Order::Hold => String::from("holding"),
    }
}

fn main() {
    let marks = HashMap::from([("the light", 85), ("the wreck", 900)]);
    for order in [Order::Steer("the light"), Order::Steer("the wreck"), Order::Hold] {
        println!("{}", answer(&order, &marks));
    }
}
```

```
steering 85 for the light
no bearing for the wreck
holding
```

An arm with such a condition is left with its value, and what follows it is
what there is to do otherwise:

```lisp
(defun answer (order marks)
  "fn answer(order: &Order, marks: &HashMap<&str, u32>) -> String"
  (declare (type order order)
           (type hash-table marks))
  (block arm
    (when (typep order 'order-steer)
      (let ((mark (order-steer-0 order)))
        (let ((m385 (hash-map-get marks mark)))
          (when (some-p m385)
            (let ((bearing (some-value m385)))
              (declare (type (unsigned-byte 32) bearing))
              (when (< bearing 360)
                (return-from arm (fmt "steering ~D for ~A" bearing mark))))))))
    (if (typep order 'order-steer)
        (let ((mark (order-steer-0 order)))
          (fmt "no bearing for ~A" mark))
        (to-string "holding"))))
```

What is missing is in [known gaps](../known-gaps.md#patterns).

---

[The other reference pages](README.md) · [Known gaps](../known-gaps.md) · [All the documentation](../README.md)
