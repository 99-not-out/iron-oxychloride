// demo.rs -- a tour of clrust.
//
// Every `fn` in this file becomes an ordinary Common Lisp function, compiled
// to machine code by SBCL. It is also plain Rust: `rustc demo.rs` builds it.
//
// In Emacs (bin/clrust-emacs):
//   C-c C-k   compile the file           C-c C-c   compile the item at the cursor
//   C-c RET   show the Lisp it becomes   C-c C-r   run main
//   C-c C-z   go to the Lisp REPL and call things: (add 1 2)

// ---------------------------------------------------------------- functions

fn add(a: u32, b: u32) -> u32 {
    a.wrapping_add(b)
}

fn fib(n: u64) -> u64 {
    if n < 2 { n } else { fib(n - 1) + fib(n - 2) }
}

fn collatz_steps(start: u64) -> u32 {
    let mut n = start;
    let mut steps = 0;
    while n != 1 {
        n = if n % 2 == 0 { n / 2 } else { 3 * n + 1 };
        steps += 1;
    }
    steps
}

// ------------------------------------------------------- structs and enums

#[derive(Debug, Clone, Copy, PartialEq)]
struct Point {
    x: i32,
    y: i32,
}

impl Point {
    fn new(x: i32, y: i32) -> Point {
        Point { x, y }
    }

    fn manhattan(&self, other: &Point) -> i32 {
        (self.x - other.x).abs() + (self.y - other.y).abs()
    }

    fn shift(&mut self, dx: i32, dy: i32) {
        self.x += dx;
        self.y += dy;
    }
}

#[derive(Debug)]
enum Shape {
    Circle { center: Point, radius: f64 },
    Rect { corner: Point, width: f64, height: f64 },
    Dot(Point),
}

fn area(shape: &Shape) -> f64 {
    match shape {
        Shape::Circle { radius, .. } => 3.141592653589793 * radius * radius,
        Shape::Rect { width, height, .. } => width * height,
        Shape::Dot(_) => 0.0,
    }
}

fn summary(shape: &Shape) -> String {
    match shape {
        Shape::Circle { center, radius } => {
            format!("a circle of radius {} around ({}, {})", radius, center.x, center.y)
        }
        Shape::Rect { corner, width, height } => {
            format!("a {}x{} box at ({}, {})", width, height, corner.x, corner.y)
        }
        Shape::Dot(p) => format!("a dot at ({}, {})", p.x, p.y),
    }
}

// ------------------------------------------------------------------ panics
//
// A panic is a Lisp condition. Call these from the REPL with bad input and
// you land in the debugger, which offers to supply a value and carry on:
//
//   (parse-port "http")       (average (vector))       (checked-add 200 100)

fn parse_port(text: &str) -> u16 {
    text.trim().parse::<u16>().unwrap()
}

fn total_ports(a: &str, b: &str) -> u32 {
    parse_port(a) as u32 + parse_port(b) as u32
}

fn average(xs: &[i32]) -> i32 {
    let total: i32 = xs.iter().sum();
    total / xs.len() as i32
}

fn checked_add(a: u8, b: u8) -> u8 {
    a + b
}

// -------------------------------------------- Option, Result, collections

fn safe_div(a: i32, b: i32) -> Option<i32> {
    if b == 0 { None } else { Some(a / b) }
}

fn parse_sum(text: &str) -> Result<i32, String> {
    let mut total = 0;
    for word in text.split_whitespace() {
        let n = word
            .parse::<i32>()
            .map_err(|_| format!("`{}` is not a number", word))?;
        total += n;
    }
    Ok(total)
}

fn primes_below(limit: usize) -> Vec<usize> {
    let mut sieve = vec![true; limit];
    let mut primes = Vec::new();
    for n in 2..limit {
        if sieve[n] {
            primes.push(n);
            let mut multiple = n * n;
            while multiple < limit {
                sieve[multiple] = false;
                multiple += n;
            }
        }
    }
    primes
}

// -------------------------------------------------------------------- main

fn main() {
    println!("add(1, 2) = {}", add(1, 2));
    println!("add(u32::MAX, 2) = {}", add(u32::MAX, 2));
    println!("fib(30) = {}", fib(30));
    println!("collatz_steps(27) = {}", collatz_steps(27));

    let home = Point::new(0, 0);
    let mut here = Point::new(3, -4);
    println!("{:?} is {} blocks from home", here, here.manhattan(&home));
    here.shift(-3, 4);
    println!("after the walk back: {:?}, home again: {}", here, here == home);

    let shapes = vec![
        Shape::Circle { center: home, radius: 1.5 },
        Shape::Rect { corner: Point::new(1, 1), width: 4.0, height: 2.5 },
        Shape::Dot(Point::new(7, 7)),
    ];
    for shape in &shapes {
        println!("{:<40} area {:>6.2}", summary(shape), area(shape));
    }
    let total: f64 = shapes.iter().map(area).sum();
    println!("total area {:.3}", total);

    println!("{:?} {:?}", safe_div(7, 2), safe_div(7, 0));
    println!("{:?}", parse_sum("1 2 3 39"));
    println!("{:?}", parse_sum("1 2 three"));
    println!("ports: {}", total_ports("8080", " 443 "));
    println!("average: {}", average(&[3, 5, 10]));

    let primes = primes_below(50);
    println!("{} primes below 50: {:?}", primes.len(), primes);
    let squares: Vec<u64> = (1..=10).map(|n| n * n).filter(|n| n % 2 == 1).collect();
    println!("odd squares: {:?}", squares);
}
