// A method with type parameters of its own, in an impl that has none: its body is checked
// where it is written like that of any generic function, and what it calls on a parameter
// is what the bound gives.
trait Area {
    fn area(&self) -> i32;
}

struct Plot(i32);

impl Plot {
    fn area(&self) -> i32 {
        -self.0
    }
}

impl Area for Plot {
    fn area(&self) -> i32 {
        self.0 * self.0
    }
}

// in the impl of a trait
trait Tool {
    fn weigh<T: Area>(&self, x: &T) -> i32;
    fn weigh_twice<T: Area>(&self, x: &T) -> i32 {
        self.weigh(x) + x.area()
    }
}

struct Scale;
struct Rod(i32);

impl Tool for Scale {
    fn weigh<T: Area>(&self, x: &T) -> i32 {
        x.area()
    }
}

impl Tool for Rod {
    fn weigh<T: Area>(&self, x: &T) -> i32 {
        x.area() + self.0
    }
    fn weigh_twice<T: Area>(&self, x: &T) -> i32 {
        x.area() * 2
    }
}

// in an impl of the type's own
impl Scale {
    fn larger<T>(&self, a: T, b: T) -> T
    where
        T: Area,
    {
        if a.area() >= b.area() { a } else { b }
    }

    fn made<T: Default + Area>() -> i32 {
        T::default().area()
    }
}

#[derive(Default)]
struct Yard(i32);

impl Yard {
    fn area(&self) -> i32 {
        1000
    }
    fn default() -> Yard {
        Yard(-1)
    }
}

impl Area for Yard {
    fn area(&self) -> i32 {
        self.0 + 5
    }
}

// and in an enum's
enum Gauge {
    Fine,
    Coarse,
}

impl Gauge {
    fn read<T: Area>(&self, of: &T) -> i32 {
        match self {
            Gauge::Fine => of.area(),
            Gauge::Coarse => of.area() / 2,
        }
    }
}

fn main() {
    let plot = Plot(3);
    println!("{} {}", plot.area(), Scale.weigh(&plot));
    println!("{} {}", Scale.weigh_twice(&plot), Rod(1).weigh_twice(&plot));
    println!("{} {}", Rod(100).weigh(&plot), Scale.larger(Plot(2), Plot(-4)).0);
    println!("{} {}", Scale::made::<Yard>(), Yard::default().area());
    println!("{} {}", Gauge::Fine.read(&plot), Gauge::Coarse.read(&Yard(3)));
}
