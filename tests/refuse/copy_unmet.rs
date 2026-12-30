// A struct or an enum is Copy only if each of its fields is: whether a
// derive says that it is, or an impl that is written out.
struct Flint;

#[derive(Clone, Copy)]
struct Lamp {
    wick: String,
}

#[derive(Clone, Copy)]
enum Light {
    Out,
    Lit(Vec<u8>),
}

// (and the derive of Clone has its own to say of the same field)
#[derive(Clone, Copy)]
struct Both {
    count: u8,
    flint: Flint,
}

struct Wick {
    strands: Vec<u8>,
    lit: bool,
}

impl Clone for Wick {
    fn clone(&self) -> Wick {
        Wick { strands: self.strands.clone(), lit: self.lit }
    }
}

impl Copy for Wick {}

enum Flame {
    Out,
    Lit(String),
}

impl Clone for Flame {
    fn clone(&self) -> Flame {
        Flame::Out
    }
}

impl Copy for Flame {}

// What the impl asks of T is all that T is known to be.
#[derive(Clone)]
struct Held<T>(T);

impl<T: Clone> Copy for Held<T> {}

// (This one can be: each field is Copy where the impl is for.)
#[derive(Clone)]
struct Kept<T>(T, u8);

impl<T: Copy> Copy for Kept<T> {}

fn main() {
    let _ = (Flint, Light::Out, Flame::Out);
}
