// What a method with type parameters of its own asks of them that no bound promises is
// refused where it is written, though the impl it is in has no parameters and nothing calls it.
trait Area {
    fn area(&self) -> i32;
}

trait Tool {
    fn weigh<T: Area>(&self, x: &T) -> i32;
}

struct Scale;

impl Tool for Scale {
    fn weigh<T: Area>(&self, x: &T) -> i32 {
        x.area() + x.depth()
    }
}

impl Scale {
    fn longer<T>(&self, a: T, b: T) -> T {
        if a.len() > 1 { a } else { b }
    }

    fn told<T: Area>(of: &T) -> String {
        format!("{}", of)
    }
}

enum Gauge {
    Fine,
}

impl Gauge {
    fn read<T>(&self, of: &T) -> i32 {
        of.area()
    }
}

fn main() {}
