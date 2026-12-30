// A derive asks its trait of every field: where the type of a field has no
// impl, rustc says so at the field, in the words of what the derive wrote
// there.
use std::collections::HashMap;

struct Flint;
struct Chert;

#[derive(Clone)]
struct Kit {
    flint: Flint,
    count: u8,
}

#[derive(Debug)]
struct Shelf(u8, Flint);

#[derive(PartialEq)]
struct Pouch {
    flint: Flint,
}

#[derive(PartialEq, Eq)]
struct Ledge {
    weight: f64,
}

#[derive(PartialEq, PartialOrd)]
struct Rank {
    flint: Flint,
}

// With `Ord` beside it, `PartialOrd` asks nothing more of a field.
#[derive(PartialEq, Eq, PartialOrd, Ord)]
struct Order {
    names: HashMap<u8, u8>,
    flint: Flint,
    depth: f64,
}

#[derive(Hash)]
struct Mark {
    depth: f32,
}

#[derive(Default)]
struct Store(u8, Flint);

#[derive(Debug, Clone)]
enum Find {
    Nothing,
    Stone(Flint),
    Pair { left: Flint, right: u8 },
}

// What a derive asks of a type parameter is its own bound: the field that
// is no parameter is the one at fault.
#[derive(Clone, Debug)]
struct Crate<T> {
    item: T,
    pub flint: Flint,
}

// Where the type of a field is made of one that has not the trait, that one
// is the reason: except that an `==` is said of the field's whole type.
#[derive(Clone, Debug, PartialEq, Hash, Default)]
struct Rack {
    stones: Vec<Flint>,
    maybe: Option<Chert>,
    boxed: Box<Flint>,
}

// One call prints all the fields of a struct: what two of them lack is said
// of the first.
#[derive(Debug)]
struct Two {
    flint: Flint,
    count: u8,
    chert: Chert,
    more: Flint,
}

// A tuple is Clone by itself: rustc says which part is not, and in which
// tuple.
#[derive(Clone)]
struct Rows {
    row: [Flint; 2],
    pair: (Flint, Chert),
}

// The fields of a variant are compared through references.
#[derive(PartialEq, PartialOrd)]
enum Finds {
    Nothing,
    Stone(Flint),
}

#[derive(Debug, Clone, PartialEq)]
struct Lent<'a> {
    flint: &'a Flint,
}

// A derive writes an impl like another: what its trait asks of every type
// that implements it is asked of this one, and said at its name.
#[derive(Eq)]
struct Same(u8);

#[derive(Ord)]
struct Ranked(u8);

#[derive(PartialOrd)]
struct Half(u8);

#[derive(Copy)]
struct Alone(u8);

fn main() {
    let _ = (Flint, Chert);
}
