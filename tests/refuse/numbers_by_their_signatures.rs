// What a number has is what its own type has. A number that nothing had
// given a type to by the time that a method is called on it has the methods
// of none; and `f64::consts` is a module only after a `use std::f64;`.

fn no_type_yet() {
    let mut depth = 5;
    let far = depth.abs();
    depth = 7u8;
    println!("{} {}", far, depth);
}

fn no_module_by_that_name() {
    println!("{}", f64::consts::PI);
}

fn nor_of_the_smaller_one() {
    let half = f32::consts::PI / 2.0;
    println!("{}", half);
}

fn main() {}
