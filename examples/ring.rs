// ring.rs -- generics: a ring buffer of anything.
//
// Something generic is not one Lisp function but one for each set of types
// it is used with: `tally` below becomes TALLY<I32> and TALLY<STRING>, and
// `Ring<T>` becomes the structs RING<F64>, RING<STRING> and RING<USIZE>.
// Nothing is made for a type until Rust code uses it with that type.
//
// In Emacs (bin/clrust-emacs), compile with C-c C-k and run main with
// C-c C-r. Then, with the cursor in something generic:
//   C-c RET   show every Lisp function made from it
//   C-c C-t   trace them all          C-c M-d   disassemble them all
//   C-c C-y   start a call to one of them in the Lisp REPL
//
// From the Lisp REPL (C-c C-z):
//   (tally<i32> (vector 3 1 3) 3)
//   (let ((r (ring<f64>.new 2))) (ring<f64>.push r 1d0) r)
//   (rust:eval "tally(&['a', 'b', 'a'], &'a')")     ; makes TALLY<CHAR>
//   (apropos "TALLY<")

use std::fmt;

// ------------------------------------------------------------ a generic struct

/// The last `capacity` things pushed, oldest first.
#[derive(Debug, Clone)]
struct Ring<T> {
    slots: Vec<T>,
    capacity: usize,
    oldest: usize,
}

impl<T: Clone> Ring<T> {
    fn new(capacity: usize) -> Ring<T> {
        Ring { slots: Vec::new(), capacity, oldest: 0 }
    }

    fn push(&mut self, item: T) {
        if self.slots.len() < self.capacity {
            self.slots.push(item);
        } else {
            self.slots[self.oldest] = item;
            self.oldest = (self.oldest + 1) % self.capacity;
        }
    }

    fn to_vec(&self) -> Vec<T> {
        let mut items = Vec::new();
        for i in 0..self.slots.len() {
            items.push(self.slots[(self.oldest + i) % self.slots.len()].clone());
        }
        items
    }

    // A method with a type parameter of its own: a ring of one type becomes
    // a ring of another.
    fn map<U: Clone, F: Fn(&T) -> U>(&self, f: F) -> Ring<U> {
        let mut ring = Ring::new(self.capacity);
        for item in self.to_vec().iter() {
            ring.push(f(item));
        }
        ring
    }
}

// --------------------------------------------- traits, for every Ring at once

impl<T: Clone + fmt::Display> fmt::Display for Ring<T> {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        write!(f, "(")?;
        for (i, item) in self.to_vec().iter().enumerate() {
            if i > 0 {
                write!(f, " ")?;
            }
            write!(f, "{}", item)?;
        }
        write!(f, ")")
    }
}

trait Average {
    fn average(&self) -> f64;
}

// Only for rings of things that turn into an f64: `words.average()` in main
// would be a compile error.
impl<T: Clone + Into<f64>> Average for Ring<T> {
    fn average(&self) -> f64 {
        let items = self.to_vec();
        let mut total = 0.0;
        for item in items.iter() {
            total += item.clone().into();
        }
        total / items.len() as f64
    }
}

// ---------------------------------------------------------- generic functions

fn tally<T: PartialEq>(items: &[T], wanted: &T) -> usize {
    let mut count = 0;
    for item in items {
        if item == wanted {
            count += 1;
        }
    }
    count
}

fn fill<T: Clone, I: IntoIterator<Item = T>>(capacity: usize, items: I) -> Ring<T> {
    let mut ring = Ring::new(capacity);
    for item in items {
        ring.push(item);
    }
    ring
}

// -------------------------------------------------------------------- main

fn main() {
    let mut temperatures = Ring::new(3);
    for reading in [18.5, 19.0, 21.5, 22.0] {
        temperatures.push(reading);
    }
    println!("last three readings {} average {:.2}", temperatures, temperatures.average());

    let words = fill(2, "a ring forgets what it cannot hold".split(' ').map(String::from));
    println!("last two words {}", words);

    let lengths = words.map(|word| word.len());
    println!("their lengths {} and as a Vec {:?}", lengths, lengths.to_vec());

    let small: Ring<u8> = fill(4, vec![2, 4, 6, 8, 10]);
    println!("{} average {}", small, small.average());

    let rolls = [3, 1, 3, 6, 3];
    println!("threes rolled: {}", tally(&rolls, &3));
    println!("times `hold` was said: {}", tally(&words.to_vec(), &String::from("hold")));
}
