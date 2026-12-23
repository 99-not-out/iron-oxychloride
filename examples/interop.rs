// interop.rs -- Rust calling Lisp.
//
// An `extern "Lisp"` block declares Lisp functions with Rust types; after
// that they are called like any other function. The types are a promise,
// not a proof: what comes back from Lisp is checked at run time.

extern "Lisp" {
    // name the Lisp function when it is spelled differently
    #[link_name = "cl:gcd"]
    fn gcd(a: i64, b: i64) -> i64;

    #[link_name = "cl:isqrt"]
    fn isqrt(n: u64) -> u64;

    #[link_name = "cl:string-upcase"]
    fn shout(text: &str) -> String;

    #[link_name = "cl:get-universal-time"]
    fn now() -> u64;
}

#[derive(Debug, Clone, Copy, PartialEq)]
struct Ratio {
    num: i64,
    den: i64,
}

impl Ratio {
    fn new(num: i64, den: i64) -> Ratio {
        let g = gcd(num, den);
        Ratio { num: num / g, den: den / g }
    }

    fn add(&self, other: &Ratio) -> Ratio {
        Ratio::new(self.num * other.den + other.num * self.den, self.den * other.den)
    }
}

fn is_square(n: u64) -> bool {
    let root = isqrt(n);
    root * root == n
}

// lisp!("...") drops into Lisp for one expression. Rust locals are in
// scope by name, and the type it must produce comes from the context.
fn factorial(n: u32) -> u128 {
    let result: u128 = lisp!("(reduce #'* (loop for i from 1 to n collect i))");
    result
}

fn main() {
    let half = Ratio::new(2, 4);
    let third = Ratio::new(1, 3);
    println!("{:?} + {:?} = {:?}", half, third, half.add(&third));
    println!("squares below 30: {:?}", (1..30).filter(|n| is_square(*n)).collect::<Vec<u64>>());
    println!("{}", shout("hello from rust"));
    println!("30! = {}", factorial(30));
    println!("the clock reads something after 2025: {}", now() > 3_944_678_400);
}
