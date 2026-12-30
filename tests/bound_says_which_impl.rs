// A type that implements one trait more than once, with different type arguments: which
// impl a call means is what the bound says, or the path, and not the first that would do.
use std::fmt::Debug;

trait Convert<T> {
    fn convert(&self) -> T;

    fn twice(&self) -> (T, T) {
        (self.convert(), self.convert())
    }
}

struct Celsius(f64);

impl Convert<f64> for Celsius {
    fn convert(&self) -> f64 {
        self.0
    }
}

impl Convert<String> for Celsius {
    fn convert(&self) -> String {
        format!("{}C", self.0)
    }
}

impl Convert<i32> for Celsius {
    fn convert(&self) -> i32 {
        self.0 as i32
    }
    fn twice(&self) -> (i32, i32) {
        (0, 0)
    }
}

fn shown<X: Convert<String>>(x: &X) -> String {
    format!("{:?}", x.convert())
}

fn length<X: Convert<String>>(x: &X) -> usize {
    x.convert().len()
}

fn halved<X>(x: &X) -> f64
where
    X: Convert<f64>,
{
    x.convert() / 2.0
}

fn both<X: Convert<String> + Convert<i32>>(x: &X) -> String {
    let text: String = x.convert();
    let whole: i32 = x.convert();
    format!("{} {}", text, whole)
}

fn pairs<X: Convert<i32>>(x: &X) -> (i32, i32) {
    x.twice()
}

fn pairs_of_text<X: Convert<String>>(x: &X) -> (String, String) {
    x.twice()
}

fn any<T: Debug, X: Convert<T>>(x: &X) -> String {
    format!("{:?}", x.convert())
}

// a function with no `self`, and a constant, of a trait that is implemented twice
trait Made<From> {
    const NAME: &'static str;
    fn made(from: From) -> Self;
}

#[derive(Debug)]
struct Tag(String);

impl Made<u8> for Tag {
    const NAME: &'static str = "byte";
    fn made(from: u8) -> Tag {
        Tag(format!("#{}", from))
    }
}

impl Made<&str> for Tag {
    const NAME: &'static str = "text";
    fn made(from: &str) -> Tag {
        Tag(from.to_uppercase())
    }
}

fn tagged<T: Made<u8> + Debug>(n: u8) -> String {
    format!("{:?} {}", T::made(n), <T as Made<u8>>::NAME)
}

fn tagged_text<'a, T: Made<&'a str> + Debug>(s: &'a str) -> String {
    format!("{:?} {}", T::made(s), <T as Made<&'a str>>::NAME)
}

fn main() {
    let c = Celsius(21.5);
    println!("{} {} {}", shown(&c), length(&c), halved(&c));
    println!("{}", both(&c));
    println!("{:?} {:?}", pairs(&c), pairs_of_text(&c));
    println!("{} {} {}", any::<f64, _>(&c), any::<String, _>(&c), any::<i32, _>(&c));
    // by the trait's path, with its argument written
    println!("{} {:?}", Convert::<String>::convert(&c), <Celsius as Convert<i32>>::convert(&c));
    println!("{:?} {:?}", <Celsius as Convert<f64>>::twice(&c), <Celsius as Convert<i32>>::twice(&c));
    let text: String = c.convert();
    let n: f64 = c.convert();
    println!("{} {}", text, n);
    println!("{} | {}", tagged::<Tag>(7), tagged_text::<Tag>("deck"));
}
