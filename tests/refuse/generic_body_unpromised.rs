// Nothing here is called. Each body asks of a type parameter what no bound
// of it promises, and is refused where it is written.
use std::fmt::Display;

trait Area {
    fn area(&self) -> i32;
    fn twice(&self) -> i32 {
        self.area() + self.perimeter()
    }
}

struct Fenced<T>(T);

impl<T> Fenced<T> {
    fn total(&self) -> i32 {
        self.0.area()
    }
}

fn unused<T>(x: T) -> T {
    x.nowhere()
}

fn summed<T>(a: T, b: T) -> T {
    a + b
}

fn shown<T>(x: T) -> String {
    format!("{}", x)
}

fn larger<T>(a: T, b: T) -> bool {
    a > b
}

fn same<T>(a: &T, b: &T) -> bool {
    a == b
}

fn made<T>() -> T {
    T::new()
}

fn listed<T: Display>(x: &T) -> usize {
    x.len()
}

fn negated<T>(x: T) -> T {
    -x
}

fn handed_on<T>(x: T) -> String {
    listed(&x);
    String::new()
}

fn main() {}
