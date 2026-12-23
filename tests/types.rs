// Structs, enums, impl blocks, match.

#[derive(Debug, Clone, Copy, PartialEq)]
struct Point {
    x: i32,
    y: i32,
}

impl Point {
    const ORIGIN: Point = Point { x: 0, y: 0 };

    fn new(x: i32, y: i32) -> Point {
        Point { x, y }
    }

    fn manhattan(&self) -> i32 {
        self.x.abs() + self.y.abs()
    }

    fn translate(&mut self, dx: i32, dy: i32) {
        self.x += dx;
        self.y += dy;
    }

    fn scaled(self, k: i32) -> Self {
        Point { x: self.x * k, y: self.y * k }
    }
}

#[derive(Debug, Clone, PartialEq)]
enum Shape {
    Circle { center: Point, radius: f64 },
    Rect(Point, Point),
    Unit,
}

impl Shape {
    fn area(&self) -> f64 {
        match self {
            Shape::Circle { radius, .. } => 3.14159 * radius * radius,
            Shape::Rect(a, b) => ((b.x - a.x) * (b.y - a.y)).abs() as f64,
            Shape::Unit => 1.0,
        }
    }

    fn name(&self) -> &'static str {
        match self {
            Shape::Circle { .. } => "circle",
            Shape::Rect(..) => "rect",
            Shape::Unit => "unit",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq)]
enum Direction {
    North,
    East,
    South,
    West,
}

impl Direction {
    fn turn_right(self) -> Direction {
        match self {
            Direction::North => Direction::East,
            Direction::East => Direction::South,
            Direction::South => Direction::West,
            Direction::West => Direction::North,
        }
    }
}

#[derive(Debug)]
struct Pair(i32, String);

#[derive(Debug)]
struct Marker;

#[derive(Debug)]
struct Line {
    from: Point,
    to: Point,
    label: String,
}

enum Expr {
    Num(i64),
    Add(Box<Expr>, Box<Expr>),
    Mul(Box<Expr>, Box<Expr>),
    Neg(Box<Expr>),
}

fn eval(e: &Expr) -> i64 {
    match e {
        Expr::Num(n) => *n,
        Expr::Add(a, b) => eval(a) + eval(b),
        Expr::Mul(a, b) => eval(a) * eval(b),
        Expr::Neg(a) => -eval(a),
    }
}

fn describe(n: i32) -> String {
    match n {
        0 => String::from("zero"),
        1 | 2 | 3 => String::from("a few"),
        4..=9 => String::from("several"),
        n if n < 0 => format!("negative {}", -n),
        _ => String::from("many"),
    }
}

fn quadrant(p: Point) -> &'static str {
    match (p.x >= 0, p.y >= 0) {
        (true, true) => "I",
        (false, true) => "II",
        (false, false) => "III",
        (true, false) => "IV",
    }
}

fn main() {
    let mut p = Point::new(3, -4);
    println!("{:?} manhattan {}", p, p.manhattan());
    p.translate(1, 1);
    println!("{:?}", p);
    let q = p;            // Point is Copy
    p.x = 100;
    println!("{:?} {:?} {}", p, q, p == q);
    println!("{:?}", q.scaled(3));
    println!("{:?}", Point::ORIGIN);
    println!("{:#?}", q);

    let shapes = vec![
        Shape::Circle { center: Point::new(0, 0), radius: 2.0 },
        Shape::Rect(Point::new(0, 0), Point::new(3, 4)),
        Shape::Unit,
    ];
    for s in &shapes {
        println!("{} area {:.2}", s.name(), s.area());
    }
    println!("{:?}", shapes[1]);
    println!("{:?}", shapes[0]);
    println!("{}", shapes[2] == Shape::Unit);

    let mut d = Direction::North;
    for _ in 0..5 {
        d = d.turn_right();
    }
    println!("{:?} {}", d, d == Direction::East);
    println!("{}", Direction::West as i32);

    let pair = Pair(7, String::from("seven"));
    println!("{:?} {} {}", pair, pair.0, pair.1);
    println!("{:?}", Marker);

    let line = Line { from: Point::new(0, 0), to: Point::new(1, 1), label: "diag".to_string() };
    println!("{:?}", line);
    println!("{:#?}", line);
    let Line { from, to, .. } = line;
    println!("{} {}", from.x + to.x, from.y + to.y);

    let e = Expr::Add(
        Box::new(Expr::Num(2)),
        Box::new(Expr::Mul(Box::new(Expr::Num(3)), Box::new(Expr::Neg(Box::new(Expr::Num(4)))))),
    );
    println!("eval = {}", eval(&e));

    for n in [0, 2, 7, -3, 50] {
        println!("{} -> {}", n, describe(n));
    }
    println!("{} {}", quadrant(Point::new(1, 1)), quadrant(Point::new(-1, -1)));

    // struct update syntax, nested mutation
    let base = Point { x: 1, y: 2 };
    let moved = Point { x: 10, ..base };
    println!("{:?} {:?}", base, moved);
    let mut l2 = Line { from: base, to: moved, label: String::new() };
    l2.from.x = 99;
    l2.label.push_str("edited");
    println!("{:?} {:?}", l2, base);

    // tuples
    let t = (1, "two", 3.0);
    let (a, b, c) = t;
    println!("{} {} {} {:?}", a, b, c, t);
    let mut tt = (1, 2);
    tt.0 += 10;
    let copy = tt;
    tt.1 = 0;
    println!("{:?} {:?}", tt, copy);

    // if let / while let / matches!
    let circle = &shapes[0];
    if let Shape::Circle { radius, .. } = circle {
        println!("radius {}", radius);
    }
    println!("{}", matches!(shapes[1], Shape::Rect(..)));
    let mut stack = vec![1, 2, 3];
    while let Some(top) = stack.pop() {
        print!("{} ", top);
    }
    println!();
}
