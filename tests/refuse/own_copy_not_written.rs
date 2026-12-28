// A generic type is not Copy where its `impl Copy` does not say so: for a
// type argument that the `impl` asks to be Copy and that is not, or for
// another type than the one it is written out for.

use std::marker::PhantomData;

#[derive(Clone, Copy)]
struct Derived<T> {
    at: usize,
    of: PhantomData<T>,
}

#[derive(Clone)]
struct Bounded<T> {
    held: T,
}

impl<T: Copy> Copy for Bounded<T> {}

struct Labelled<V, L> {
    value: V,
    label: PhantomData<L>,
}

impl<V: Clone, L> Clone for Labelled<V, L> {
    fn clone(&self) -> Self {
        Labelled { value: self.value.clone(), label: PhantomData }
    }
}

impl<V: Copy, L> Copy for Labelled<V, L> {}

#[derive(Clone)]
struct Pair<T> {
    left: T,
    right: T,
}

impl Copy for Pair<u8> {}

fn derive_asks_it_of_every_argument() {
    let slot: Derived<String> = Derived { at: 1, of: PhantomData };
    let first = slot;
    let second = slot;
    println!("{} {}", first.at, second.at);
}

fn the_bound_is_not_met() {
    let name = Bounded { held: String::from("name") };
    let first = name;
    let second = name;
    println!("{} {}", first.held, second.held);
}

fn the_bound_is_met() {
    let count = Bounded { held: 3 };
    let first = count;
    let second = count;
    println!("{} {}", first.held, second.held);
}

fn it_is_the_first_that_has_to_be() {
    let name: Labelled<String, u8> = Labelled { value: String::new(), label: PhantomData };
    let first = name;
    let second = name;
    println!("{} {}", first.value, second.value);
}

fn written_out_for_another_type() {
    let wide = Pair { left: 1u32, right: 2u32 };
    let first = wide;
    let second = wide;
    println!("{} {}", first.left, second.right);
}

fn main() {
    derive_asks_it_of_every_argument();
    the_bound_is_not_met();
    the_bound_is_met();
    it_is_the_first_that_has_to_be();
    written_out_for_another_type();
}
