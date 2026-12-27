// Shapes behind a trait, asked for their areas: calls through dyn.

const SHAPES: usize = 20_000;
const ROUNDS: u32 = 1_500;

trait Shape {
    fn area(&self) -> f64;
    fn grow(&mut self, by: f64);
}

struct Disc {
    radius: f64,
}

struct Slab {
    wide: f64,
    deep: f64,
}

struct Wedge {
    base: f64,
    rise: f64,
}

impl Shape for Disc {
    fn area(&self) -> f64 {
        3.141592653589793 * self.radius * self.radius
    }
    fn grow(&mut self, by: f64) {
        self.radius += by;
    }
}

impl Shape for Slab {
    fn area(&self) -> f64 {
        self.wide * self.deep
    }
    fn grow(&mut self, by: f64) {
        self.wide += by;
    }
}

impl Shape for Wedge {
    fn area(&self) -> f64 {
        0.5 * self.base * self.rise
    }
    fn grow(&mut self, by: f64) {
        self.rise += by;
    }
}

fn main() {
    let mut shapes: Vec<Box<dyn Shape>> = Vec::new();
    for i in 0..SHAPES {
        let size = 1.0 + (i % 7) as f64;
        match i % 3 {
            0 => shapes.push(Box::new(Disc { radius: size })),
            1 => shapes.push(Box::new(Slab { wide: size, deep: 2.0 })),
            _ => shapes.push(Box::new(Wedge { base: 3.0, rise: size })),
        }
    }
    let mut total = 0.0;
    for _ in 0..ROUNDS {
        for shape in shapes.iter_mut() {
            shape.grow(0.125);
        }
        for shape in shapes.iter() {
            total += shape.area();
        }
    }
    println!("{:.3}", total);
}
