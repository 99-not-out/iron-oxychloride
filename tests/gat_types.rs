// Associated types that are given a type, `type Of<T>`: a family of types, of
// which the implementor says what each is.

use std::collections::VecDeque;
use std::fmt::Debug;
use std::rc::Rc;
use std::sync::Arc;

// what things are kept in
trait Family {
    type Of<T>;
    fn new<T>() -> Self::Of<T>;
    fn add<T>(to: &mut Self::Of<T>, what: T);
    fn take<T>(from: &mut Self::Of<T>) -> Option<T>;

    fn one<T>(what: T) -> Self::Of<T> {
        let mut kept = Self::new();
        Self::add(&mut kept, what);
        kept
    }
}

struct Stacks;
struct Queues;
struct Single;

impl Family for Stacks {
    type Of<T> = Vec<T>;
    fn new<T>() -> Vec<T> {
        Vec::new()
    }
    fn add<T>(to: &mut Vec<T>, what: T) {
        to.push(what);
    }
    fn take<T>(from: &mut Vec<T>) -> Option<T> {
        from.pop()
    }
}

impl Family for Queues {
    type Of<U> = VecDeque<U>;
    fn new<T>() -> Self::Of<T> {
        VecDeque::new()
    }
    fn add<T>(to: &mut Self::Of<T>, what: T) {
        to.push_back(what);
    }
    fn take<T>(from: &mut Self::Of<T>) -> Option<T> {
        from.pop_front()
    }
}

impl Family for Single {
    type Of<T> = Option<T>;
    fn new<T>() -> Option<T> {
        None
    }
    fn add<T>(to: &mut Option<T>, what: T) {
        *to = Some(what);
    }
    fn take<T>(from: &mut Option<T>) -> Option<T> {
        from.take()
    }
}

// two of one family, of different things
struct Hold<F: Family> {
    crates: F::Of<u32>,
    names: F::Of<String>,
}

impl<F: Family> Hold<F> {
    fn new() -> Self {
        Hold {
            crates: F::new(),
            names: F::one("none".to_string()),
        }
    }

    fn load(&mut self, weight: u32, name: &str) {
        F::add(&mut self.crates, weight);
        F::add(&mut self.names, name.to_string());
    }

    fn unload(&mut self) -> Vec<(u32, String)> {
        let mut all = vec![];
        while let (Some(weight), Some(name)) = (
            F::take(&mut self.crates),
            F::take::<String>(&mut self.names),
        ) {
            all.push((weight, name));
        }
        all
    }
}

fn both<F: Family>() -> (F::Of<u8>, <F as Family>::Of<&'static str>) {
    (F::one(1), F::one("one"))
}

// which pointer is used is for whoever uses the tree to say
trait Pointer {
    type To<T: Debug>: Clone + std::ops::Deref<Target = T>;
    fn to<T: Debug>(what: T) -> Self::To<T>;
}

struct Local;
struct Shared;

impl Pointer for Local {
    type To<T: Debug> = Rc<T>;
    fn to<T: Debug>(what: T) -> Rc<T> {
        Rc::new(what)
    }
}

impl Pointer for Shared {
    type To<T: Debug> = Arc<T>;
    fn to<T: Debug>(what: T) -> Arc<T> {
        Arc::new(what)
    }
}

fn shared_length<P: Pointer>(text: &str) -> (usize, String) {
    let one = P::to(text.to_string());
    let other = one.clone();
    (one.len() + other.len(), format!("{:?}", *other))
}

// of a type and a lifetime, and of two types
trait View {
    type Seen<'a, T: 'a>
    where
        Self: 'a;
    type Both<A, B>;
    fn see<'a, T>(&'a self, all: &'a [T]) -> Self::Seen<'a, T>;
    fn both<A, B>(&self, a: A, b: B) -> Self::Both<A, B>;
}

struct From(usize);

impl View for From {
    type Seen<'a, T: 'a> = &'a [T];
    type Both<A, B> = (B, usize, A);
    fn see<'a, T>(&'a self, all: &'a [T]) -> &'a [T] {
        &all[self.0..]
    }
    fn both<A, B>(&self, a: A, b: B) -> (B, usize, A) {
        (b, self.0, a)
    }
}

fn seen_by<V: View>(view: &V) -> V::Both<u8, char> {
    view.both(1, 'x')
}

fn run<F: Family>() {
    let mut hold = Hold::<F>::new();
    hold.load(3, "tea");
    hold.load(5, "salt");
    println!("{:?}", hold.unload());
}

/// One that is only there where the type is known leaves the trait its objects.
trait Shelf {
    type Row<T>
    where
        Self: Sized;

    fn row<T>(&self, of: T) -> Self::Row<T>
    where
        Self: Sized;

    fn width(&self) -> usize;
}

struct Pair;

impl Shelf for Pair {
    type Row<T> = (T, usize);

    fn row<T>(&self, of: T) -> (T, usize) {
        (of, self.width())
    }

    fn width(&self) -> usize {
        2
    }
}

fn widths(shelves: &[Box<dyn Shelf>]) -> usize {
    shelves.iter().map(|shelf| shelf.width()).sum()
}

fn main() {
    run::<Stacks>();
    run::<Queues>();
    run::<Single>();
    println!("{:?} {:?}", both::<Stacks>(), both::<Single>());
    let mut named: <Queues as Family>::Of<char> = Queues::one('q');
    named.push_front('p');
    println!("{named:?}");
    println!(
        "{:?} {:?}",
        shared_length::<Local>("ship"),
        shared_length::<Shared>("sea")
    );
    let view = From(1);
    println!(
        "{:?} {:?} {:?}",
        view.see(&['a', 'b', 'c']),
        view.both("a", 2.5),
        seen_by(&view)
    );

    println!("{:?} {:?}", Pair.row('x'), Pair.row("y"));
    println!("{}", widths(&[Box::new(Pair), Box::new(Pair)]));
}
