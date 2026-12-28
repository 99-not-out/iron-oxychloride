// `&self` says its type already: a type after it is one too many.

struct Crate {
    weight: u32,
}

impl Crate {
    fn peek(&self: &Self) -> u32 {
        self.weight
    }
}

fn main() {
    println!("{}", Crate { weight: 4 }.peek());
}
