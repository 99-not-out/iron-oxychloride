// A `&mut` to an iterator, given where one is taken by value, lends it for as
// long as what took it lives.
struct Every<I> {
    from: I,
}

impl<I: Iterator<Item = u32>> Every<I> {
    fn new(from: I) -> Self {
        Every { from }
    }
    fn go(&mut self) -> Option<u32> {
        self.from.next()
    }
}

fn main() {
    let mut stock = vec![1, 2, 3].into_iter();
    let mut every = Every::new(&mut stock);
    stock.next();
    every.go();
    let more = (&mut stock).take(2);
    stock.len();
    println!("{}", more.count());
}
