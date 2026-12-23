// Methods of traits that have type parameters of their own. There is no
// calling these through a trait object: each is a Lisp function per impl and
// per set of types, like any other generic function.
use std::fmt::{Debug, Display};

trait Sink {
    fn accept<T: Debug>(&mut self, item: T);

    fn accept_pair<A: Debug, B: Debug>(&mut self, a: A, b: B) {
        self.accept(a);
        self.accept(b);
    }

    fn count(&self) -> usize;
}

struct Lines(Vec<String>);

impl Sink for Lines {
    fn accept<T: Debug>(&mut self, item: T) {
        self.0.push(format!("{:?}", item));
    }

    fn count(&self) -> usize {
        self.0.len()
    }
}

struct Tally {
    seen: usize,
}

impl Sink for Tally {
    fn accept<T: Debug>(&mut self, _item: T) {
        self.seen += 1;
    }

    fn accept_pair<A: Debug, B: Debug>(&mut self, _a: A, _b: B) {
        self.seen += 20;
    }

    fn count(&self) -> usize {
        self.seen
    }
}

fn feed<S: Sink>(sink: &mut S) -> usize {
    sink.accept(1u8);
    sink.accept("two");
    sink.accept_pair(3.5, vec!['4']);
    sink.count()
}

// The impl may call its type parameters something else.
trait Cast {
    fn to<T: From<u8> + Display>(&self) -> String;
    fn pick<T>(&self, a: T, b: T) -> T;
}

impl Cast for u8 {
    fn to<T: From<u8> + Display>(&self) -> String {
        format!("{}", T::from(*self))
    }
    fn pick<T>(&self, a: T, b: T) -> T {
        if *self == 0 { a } else { b }
    }
}

impl Cast for bool {
    fn to<T: From<u8> + Display>(&self) -> String {
        format!("{}", T::from(if *self { 1 } else { 0 }))
    }
    fn pick<U>(&self, a: U, b: U) -> U {
        if *self { a } else { b }
    }
}

// A generic trait, implemented for generic types, with generic methods.
trait Transform<T> {
    fn apply<U, F: Fn(&T) -> U>(&self, f: F) -> Vec<U>;

    fn tag<L: Display>(&self, label: L) -> String;

    fn apply_both<U, V, F: Fn(&T) -> U, G: Fn(&T) -> V>(&self, f: F, g: G) -> (Vec<U>, Vec<V>) {
        (self.apply(f), self.apply(g))
    }
}

struct Shelf<T> {
    items: Vec<T>,
}

impl<T: Debug> Transform<T> for Shelf<T> {
    fn apply<U, F: Fn(&T) -> U>(&self, f: F) -> Vec<U> {
        let mut out = Vec::new();
        for item in &self.items {
            out.push(f(item));
        }
        out
    }

    fn tag<L: Display>(&self, label: L) -> String {
        format!("{}: {:?}", label, self.items)
    }
}

impl<T: Copy> Transform<T> for Option<T> {
    fn apply<U, F: Fn(&T) -> U>(&self, f: F) -> Vec<U> {
        match self {
            Some(value) => vec![f(value)],
            None => Vec::new(),
        }
    }

    fn tag<L: Display>(&self, label: L) -> String {
        format!("{} ({})", label, if self.is_some() { "some" } else { "none" })
    }
}

fn lengths<C: Transform<String>>(c: &C) -> Vec<usize> {
    c.apply(|s| s.len())
}

// What the method makes is chosen by the caller.
trait Maker {
    fn make<T: Default>(&self) -> T;
    fn make_many<T: Default + Clone>(&self, n: usize) -> Vec<T> {
        vec![self.make(); n]
    }
}

struct Blank;

impl Maker for Blank {
    fn make<T: Default>(&self) -> T {
        T::default()
    }
}

fn main() {
    let mut lines = Lines(Vec::new());
    lines.accept(7);
    lines.accept::<f32>(1.5);
    lines.accept_pair("a", Some('b'));
    Sink::accept(&mut lines, (1, 2));
    <Lines as Sink>::accept(&mut lines, [0u8; 2]);
    <Lines as Sink>::accept::<i64>(&mut lines, 9);
    Lines::accept::<char>(&mut lines, 'x');
    let by_name = <Lines as Sink>::accept::<&str>;
    by_name(&mut lines, "s");
    println!("{:?} {}", lines.0, lines.count());

    let mut tally = Tally { seen: 0 };
    println!("{} {}", feed(&mut tally), feed(&mut Lines(vec![String::from("x")])));

    println!("{} {} {}", 7u8.to::<u32>(), 7u8.to::<f64>(), true.to::<u64>());
    println!("{} {}", 0u8.pick("zero", "other"), false.pick(1.5, 2.5));

    let shelf = Shelf { items: vec![String::from("ab"), String::from("cde")] };
    println!("{:?} {:?}", shelf.apply(|s| s.to_uppercase()), lengths(&shelf));
    println!("{}", shelf.tag("words"));
    let numbers = Shelf { items: vec![1, 2, 3] };
    println!("{:?} {}", numbers.apply(|n| n * 2), numbers.tag(9));
    println!("{:?}", numbers.apply_both(|n| n + 1, |n| n.to_string()));
    println!("{:?} {:?}", Some(4).apply(|n| n + 1), None::<u8>.apply(|n| *n));
    println!("{} {}", Some(1.5).tag('x'), None::<i32>.tag("y"));
    println!("{:?}", Some('q').apply_both(|c| c.is_alphabetic(), |c| *c as u32));

    let blank = Blank;
    let zero: i32 = blank.make();
    let empty = blank.make::<String>();
    let flags: Vec<bool> = blank.make_many(2);
    println!("{} {:?} {:?} {:?}", zero, empty, flags, blank.make_many::<u8>(3));
}
