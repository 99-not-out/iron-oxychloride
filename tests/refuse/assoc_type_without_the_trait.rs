// A signature that names an associated type of one of its type parameters
// asks the trait of it. Where the parameter is known when the function is
// found, and is a type without the trait, what is said is what rustc says of
// the bound that is not met.

use std::ops::Deref;

struct Holder<T>(T);

impl<T: Deref> Holder<T> {
    fn inside(&self) -> &T::Target {
        self.0.deref()
    }
}

fn opened<T: Deref>(held: &T) -> &T::Target {
    held.deref()
}

fn of_a_method_of_the_program() {
    let held = Holder(5u8);
    let _view = held.inside();
}

fn of_a_function_told_its_type() {
    let count = 5u8;
    let _view = opened::<u8>(&count);
}

fn of_a_method_of_the_library() {
    let held: Option<u8> = Some(3);
    let _view = held.as_deref();
}

fn main() {
    of_a_method_of_the_program();
    of_a_function_told_its_type();
    of_a_method_of_the_library();
}
