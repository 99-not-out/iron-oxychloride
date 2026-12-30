// A parameter that is an `impl Trait` of a trait with type arguments, or a
// reference to one: a type parameter that has no name.

use std::ops::Add;
use std::path::{Path, PathBuf};
trait Convert<T> {
    fn convert(&self) -> T;
}
struct M(f64);
impl Convert<f64> for M {
    fn convert(&self) -> f64 {
        self.0
    }
}
impl Convert<String> for M {
    fn convert(&self) -> String {
        format!("<{}>", self.0)
    }
}
fn text(x: impl Convert<String>) -> String {
    x.convert()
}
fn both(a: impl AsRef<Path>, b: impl AsRef<Path>) -> usize {
    a.as_ref().iter().count() + b.as_ref().iter().count()
}
fn lent(a: &impl AsRef<str>) -> usize {
    a.as_ref().len()
}
fn sum(a: impl Add<i32, Output = i32> + Copy) -> i32 {
    a + 1
}
fn gen<T: Copy>(x: T, p: impl AsRef<str>) -> (T, usize) {
    (x, p.as_ref().len())
}
struct Log {
    lines: Vec<String>,
}
impl Log {
    fn put(&mut self, s: impl AsRef<str>) -> &mut Self {
        self.lines.push(s.as_ref().to_uppercase());
        self
    }
}
fn main() {
    println!("{} {}", text(M(1.5)), both("a/b", PathBuf::from("c/d/e")));
    println!(
        "{} {} {:?}",
        lent(&"abc"),
        sum(4),
        gen(7u8, String::from("four"))
    );
    let mut l = Log { lines: vec![] };
    l.put("x").put(String::from("y"));
    println!("{:?}", l.lines);
}
