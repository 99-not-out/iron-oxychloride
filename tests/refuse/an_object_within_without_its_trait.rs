// What a struct holds is taken for a `dyn Trait` where it has the trait.

use std::fmt::Display;

struct Crate<T: ?Sized> {
    label: u8,
    held: T,
}

struct Mute;

fn main() {
    let heard: Box<Crate<dyn Display>> = Box::new(Crate { label: 1, held: 5 });
    println!("{} {}", heard.label, &heard.held);
    let unheard: Box<Crate<dyn Display>> = Box::new(Crate { label: 2, held: Mute });
    println!("{}", unheard.label);
}
