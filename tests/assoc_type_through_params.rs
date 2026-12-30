// An associated type that is asked of a type with a parameter in it, in a
// body written for any type: where the impl that gives it is for whatever
// the parameter is, it is known there; where the impls are for particular
// types, it is known once the parameter is.

trait Shape {
    type Out;
    fn out(self) -> Self::Out;
}
struct Wrapper<T>(T);
impl Shape for Wrapper<u8> {
    type Out = u32;
    fn out(self) -> u32 { self.0 as u32 + 1 }
}
impl Shape for Wrapper<String> {
    type Out = usize;
    fn out(self) -> usize { self.0.len() }
}
struct Pair<T>(T, T);
impl<T> Shape for Pair<T> {
    type Out = (T, T);
    fn out(self) -> (T, T) { (self.1, self.0) }
}
fn through<T>(wrapped: Wrapper<T>) -> <Wrapper<T> as Shape>::Out
where
    Wrapper<T>: Shape,
{
    wrapped.out()
}
fn swapped<T>(pair: Pair<T>) -> <Pair<T> as Shape>::Out {
    let out: (T, T) = pair.out();
    out
}
fn items<T: Clone>(row: &Vec<T>) -> Vec<<Vec<T> as IntoIterator>::Item> {
    let mut all: Vec<T> = Vec::new();
    for item in row.clone() {
        all.push(item);
    }
    all
}
fn main() {
    println!("{} {}", through(Wrapper(4u8)), through(Wrapper(String::from("four"))));
    println!("{:?}", swapped(Pair(1, 2)));
    println!("{:?}", items(&vec!['a', 'b']));
}
