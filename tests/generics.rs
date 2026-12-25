// Generic functions, structs and enums. Each set of type arguments in use
// gets Lisp functions and structs of its own: either::<i32>, Crate<f64>.
use std::fmt::{Debug, Display};
use std::marker::PhantomData;

// ---------------------------------------------------------------- functions

fn either<T>(first: T, second: T, take_first: bool) -> T {
    if take_first { first } else { second }
}

fn is_sorted<T: PartialOrd>(items: &[T]) -> bool {
    for i in 1..items.len() {
        if items[i - 1] > items[i] {
            return false;
        }
    }
    true
}

fn clamp_all<T: PartialOrd + Copy>(items: &[T], low: T, high: T) -> Vec<T> {
    let mut out = Vec::new();
    for &item in items {
        out.push(if item < low { low } else if item > high { high } else { item });
    }
    out
}

fn labelled<T: Debug>(tag: &str, value: T) -> String {
    format!("{}={:?}", tag, value)
}

fn echo<T>(value: T) -> String
where
    T: Display,
{
    format!("{} {}", value, value)
}

fn flip<A, B>(pair: (A, B)) -> (B, A) {
    (pair.1, pair.0)
}

fn count_of<T: PartialEq>(items: &[T], wanted: &T) -> usize {
    let mut n = 0;
    for item in items {
        if item == wanted {
            n += 1;
        }
    }
    n
}

fn or_default<T: Default + PartialEq>(value: T, bad: T) -> T {
    if value == bad { T::default() } else { value }
}

fn fresh<T: Default>() -> T {
    T::default()
}

fn after<'a, T: PartialEq>(items: &'a [T], marker: &T) -> &'a [T] {
    for i in 0..items.len() {
        if items[i] == *marker {
            return &items[i + 1..];
        }
    }
    &items[items.len()..]
}

fn nest<T>(depth: u32, value: T) -> u32 {
    if depth == 0 { 0 } else { 1 + nest(depth - 1, value) }
}

fn lands_on_even<T: Into<i64>>(n: T) -> bool {
    let wide: i64 = n.into();
    if wide == 0 { true } else { lands_on_odd(wide - 1) }
}

fn lands_on_odd<T: Into<i64>>(n: T) -> bool {
    let wide: i64 = n.into();
    if wide == 0 { false } else { lands_on_even(wide - 1) }
}

fn split<T: PartialOrd + Copy>(items: &[T], pivot: T) -> (Vec<T>, Vec<T>) {
    let mut low = vec![];
    let mut high = vec![];
    for &item in items {
        if item < pivot { low.push(item) } else { high.push(item) }
    }
    (low, high)
}

fn sorted<T: PartialOrd + Copy>(items: &[T]) -> Vec<T> {
    if items.len() <= 1 {
        return items.to_vec();
    }
    let (low, high) = split(&items[1..], items[0]);
    let mut out = sorted(&low);
    out.push(items[0]);
    out.extend(sorted(&high));
    out
}

fn same<T>(x: T) -> T {
    x
}

fn call<A, B>(f: fn(A) -> B, x: A) -> B {
    f(x)
}

// ------------------------------------------------------------------ structs

#[derive(Debug, Clone, PartialEq)]
struct Crate<T> {
    label: String,
    contents: T,
}

impl<T> Crate<T> {
    fn new(label: &str, contents: T) -> Crate<T> {
        Crate { label: label.to_string(), contents }
    }

    fn peek(&self) -> &T {
        &self.contents
    }

    fn relabel(&mut self, label: &str) {
        self.label = label.to_string();
    }

    fn unpack(self) -> T {
        self.contents
    }
}

impl Crate<f64> {
    fn weight_in_grams(&self) -> f64 {
        self.contents * 1000.0
    }
}

#[derive(Debug)]
struct Duo<A, B>(A, B);

impl<A, B> Duo<A, B> {
    fn flipped(self) -> Duo<B, A> {
        Duo(self.1, self.0)
    }
}

struct Stack<T> {
    items: Vec<T>,
}

impl<T> Stack<T> {
    const LIMIT: usize = 3;

    fn new() -> Self {
        Stack { items: Vec::new() }
    }

    fn push(&mut self, item: T) -> &mut Self {
        if self.items.len() < Self::LIMIT {
            self.items.push(item);
        }
        self
    }

    fn pop(&mut self) -> Option<T> {
        self.items.pop()
    }

    fn len(&self) -> usize {
        self.items.len()
    }

    fn map<U, F: Fn(T) -> U>(self, f: F) -> Stack<U> {
        let mut out = Stack::new();
        for item in self.items {
            out.push(f(item));
        }
        out
    }
}

struct Grid<T> {
    cells: Vec<T>,
    width: usize,
}

impl<T> Grid<T>
where
    T: Clone + Default,
{
    fn new(width: usize, height: usize) -> Self {
        Grid { cells: vec![T::default(); width * height], width }
    }

    fn set(&mut self, x: usize, y: usize, value: T) {
        let at = y * self.width + x;
        self.cells[at] = value;
    }

    fn get(&self, x: usize, y: usize) -> &T {
        &self.cells[y * self.width + x]
    }

    fn row(&self, y: usize) -> Vec<T> {
        self.cells[y * self.width..(y + 1) * self.width].to_vec()
    }
}

struct Window<'a, T> {
    items: &'a [T],
    at: usize,
}

impl<'a, T> Window<'a, T> {
    fn new(items: &'a [T]) -> Window<'a, T> {
        Window { items, at: 0 }
    }

    fn current(&self) -> Option<&'a T> {
        self.items.get(self.at)
    }

    fn advance(&mut self) -> bool {
        if self.at + 1 < self.items.len() {
            self.at += 1;
            true
        } else {
            false
        }
    }
}

struct Wrapper<T = i32> {
    inner: T,
}

// -------------------------------------------------------------------- enums

#[derive(Debug)]
enum Slot<T> {
    Empty,
    Holding(T),
    Reserved { by: String, until: T },
}

impl<T> Slot<T> {
    fn is_free(&self) -> bool {
        match self {
            Slot::Empty => true,
            _ => false,
        }
    }

    fn take(self) -> Option<T> {
        match self {
            Slot::Holding(item) => Some(item),
            Slot::Empty => None,
            Slot::Reserved { until, .. } => Some(until),
        }
    }
}

#[derive(Debug)]
enum Chain<T> {
    End,
    Link(T, Box<Chain<T>>),
}

impl<T: Copy + Debug> Chain<T> {
    fn new() -> Chain<T> {
        Chain::End
    }

    fn with(self, value: T) -> Chain<T> {
        Chain::Link(value, Box::new(self))
    }

    fn len(&self) -> usize {
        match self {
            Chain::End => 0,
            Chain::Link(_, rest) => 1 + rest.len(),
        }
    }

    fn to_vec(&self) -> Vec<T> {
        let mut out = Vec::new();
        let mut at = self;
        while let Chain::Link(value, rest) = at {
            out.push(*value);
            at = rest;
        }
        out
    }
}

enum Either<L, R> {
    Left(L),
    Right(R),
}

impl<L: Display, R: Display> Either<L, R> {
    fn show(&self) -> String {
        match self {
            Either::Left(l) => format!("L({})", l),
            Either::Right(r) => format!("R({})", r),
        }
    }

    fn swap(self) -> Either<R, L> {
        match self {
            Either::Left(l) => Either::Right(l),
            Either::Right(r) => Either::Left(r),
        }
    }
}

// --------------------------------------------- a linked list, by way of Box

struct Node<T> {
    value: T,
    next: Option<Box<Node<T>>>,
}

struct List<T> {
    head: Option<Box<Node<T>>>,
    size: usize,
}

impl<T: Clone> List<T> {
    fn new() -> Self {
        List { head: None, size: 0 }
    }

    fn push_front(&mut self, value: T) {
        let old = self.head.take();
        self.head = Some(Box::new(Node { value, next: old }));
        self.size += 1;
    }

    fn pop_front(&mut self) -> Option<T> {
        match self.head.take() {
            None => None,
            Some(node) => {
                self.head = node.next;
                self.size -= 1;
                Some(node.value)
            }
        }
    }

    fn to_vec(&self) -> Vec<T> {
        let mut out = Vec::new();
        let mut at = &self.head;
        while let Some(node) = at {
            out.push(node.value.clone());
            at = &node.next;
        }
        out
    }
}

// ------------------------------------------------- aliases and PhantomData

type Table<T> = Vec<Vec<T>>;
type Outcome<T> = Result<T, String>;

fn checked_half(n: i32) -> Outcome<i32> {
    if n % 2 == 0 { Ok(n / 2) } else { Err(format!("{} is odd", n)) }
}

fn columns<T: Copy>(table: &Table<T>) -> Table<T> {
    let mut out: Table<T> = Vec::new();
    for column in 0..table[0].len() {
        let mut row = Vec::new();
        for line in table {
            row.push(line[column]);
        }
        out.push(row);
    }
    out
}

// The state of a door is part of its type, and of nothing else.
struct Open;
struct Shut;

struct Door<State> {
    name: String,
    opened: u32,
    state: PhantomData<State>,
}

impl Door<Shut> {
    fn new(name: &str) -> Door<Shut> {
        Door { name: name.to_string(), opened: 0, state: PhantomData }
    }

    fn open(self) -> Door<Open> {
        Door { name: self.name, opened: self.opened + 1, state: PhantomData }
    }
}

impl Door<Open> {
    fn shut(self) -> Door<Shut> {
        Door { name: self.name, opened: self.opened, state: PhantomData }
    }
}

impl<State> Door<State> {
    fn plate(&self) -> String {
        format!("{} (opened {} times)", self.name, self.opened)
    }
}

#[derive(Debug, Clone, Copy, PartialEq)]
struct Id<Kind> {
    number: u32,
    kind: PhantomData<Kind>,
}

#[derive(Debug, Clone, Copy, PartialEq)]
struct Order;
#[derive(Debug, Clone, Copy, PartialEq)]
struct Customer;

fn order_line(id: Id<Order>) -> String {
    format!("order #{}", id.number)
}

fn customer_line(id: Id<Customer>) -> String {
    format!("customer #{}", id.number)
}

fn main() {
    println!("{}", either(3, 4, true));
    println!("{}", either("left", "right", false));
    println!("{}", either::<f64>(1.5, 2.5, true));
    println!("{} {}", is_sorted(&[1, 2, 2, 5]), is_sorted(&["b", "a"]));
    println!("{:?}", clamp_all(&[-4, 3, 12], 0, 9));
    println!("{:?}", clamp_all(&[0.25, 7.5], 1.0, 2.0));
    println!("{:?}", clamp_all(&['a', 'm', 'z'], 'c', 'x'));
    println!("{}", labelled("n", 7u8));
    println!("{}", labelled("words", vec!["a", "b"]));
    println!("{}", echo("hey"));
    println!("{}", echo(12));
    let flipped = flip((1, "one"));
    println!("{} {}", flipped.0, flipped.1);
    println!("{}", count_of(&[1, 2, 1, 1], &1));
    println!("{}", count_of(&["x".to_string(), "y".to_string()], &"y".to_string()));
    println!("{} {}", or_default(7, -1), or_default(-1, -1));
    println!("{:?}", or_default("x".to_string(), "x".to_string()));
    let n: i64 = fresh();
    let s: String = fresh();
    let v: Vec<u8> = fresh();
    println!("{} {:?} {:?} {}", n, s, v, fresh::<bool>());
    println!("{:?} {:?}", after(&[1, 2, 3, 4], &2), after(&["a", "b"], &"z"));
    println!("{}", nest(4, "x"));
    println!("{} {} {}", lands_on_even(10u8), lands_on_odd(7i32), lands_on_even(3u32));
    println!("{:?}", sorted(&[5, 2, 9, 1, 5]));
    println!("{:?}", sorted(&[2.5, -1.0, 0.0]));
    println!("{:?}", sorted(&['q', 'a', 'm']));
    println!("{} {}", same(4), same("four"));
    // a type and a Box of it are two sets of type arguments, and so are a
    // struct of each
    println!("{} {}", labelled("plain", 7u8), labelled("boxed", Box::new(7u8)));
    println!("{}", *same(Box::new(same(4u16))) + 1);
    let plain = Crate { label: String::from("tin"), contents: 3u8 };
    let boxed = Crate { label: String::from("lead"), contents: Box::new(3u8) };
    println!("{} {} {}", plain.label, boxed.label, plain.contents + *boxed.contents);
    println!("{} {}", call(same::<u8>, 9), call(|s: &str| s.len(), "nine"));
    let doubled: Vec<i32> = vec![1, 2].into_iter().map(same).map(|n| n * 2).collect();
    println!("{:?}", doubled);

    fn pair_up<T: Clone>(x: T) -> (T, T) {
        (x.clone(), x)
    }
    println!("{:?} {:?}", pair_up(1), pair_up("z"));

    let mut apples = Crate::new("apples", 12);
    println!("{:?}", apples);
    println!("{}", apples.peek());
    apples.relabel("pears");
    println!("{}", apples.label);
    let twin = apples.clone();
    println!("{}", twin == apples);
    println!("{}", apples.unpack() + 1);
    let flour = Crate::new("flour", 1.5);
    println!("{}", flour.weight_in_grams());
    let words: Crate<Vec<String>> = Crate::new("words", vec![]);
    println!("{:?} {}", words, words.peek().len());
    let Crate { label, contents } = Crate::new("pins", ['p', 'q']);
    println!("{} {:?}", label, contents);

    let duo = Duo(7, "seven");
    println!("{:?}", duo);
    let other = duo.flipped();
    println!("{:?} {}", other, other.0.len());
    let wrapped: Vec<Duo<i32, bool>> = vec![1, 2].into_iter().map(|n| Duo(n, n > 1)).collect();
    println!("{:?}", wrapped);

    let mut stack = Stack::new();
    stack.push("a").push("bb").push("ccc").push("dddd");
    println!("{} {}", stack.len(), Stack::<u8>::LIMIT);
    let mut lengths = stack.map(|s| s.len());
    println!("{:?} {:?} {}", lengths.pop(), lengths.pop(), lengths.len());

    let mut grid: Grid<i32> = Grid::new(3, 2);
    grid.set(1, 0, 7);
    grid.set(2, 1, 9);
    println!("{} {:?} {:?}", grid.get(1, 0), grid.row(0), grid.row(1));
    let mut names = Grid::<String>::new(2, 1);
    names.set(0, 0, "ada".to_string());
    println!("{:?}", names.row(0));

    let data = [10, 20, 30];
    let mut window = Window::new(&data);
    print!("{:?}", window.current());
    while window.advance() {
        print!(" {:?}", window.current());
    }
    println!();

    let w = Wrapper { inner: 5 };
    let x: Wrapper = Wrapper { inner: 6 };
    let y: Wrapper<&str> = Wrapper { inner: "six" };
    println!("{} {} {}", w.inner, x.inner, y.inner);

    let a: Slot<i32> = Slot::Empty;
    let b = Slot::Holding('x');
    let c = Slot::Reserved { by: "Mo".to_string(), until: 9u8 };
    println!("{:?} {:?} {:?}", a, b, c);
    println!("{} {} {}", a.is_free(), b.is_free(), c.is_free());
    println!("{:?} {:?} {:?}", a.take(), b.take(), c.take());
    let somes: Vec<Slot<&str>> = vec!["a"].into_iter().map(Slot::Holding).collect();
    println!("{:?}", somes);

    let chain = Chain::new().with(1).with(2).with(3);
    println!("{} {:?}", chain.len(), chain.to_vec());
    println!("{:?}", chain);

    let e: Either<i32, &str> = Either::Left(3);
    println!("{} {}", e.show(), e.swap().show());
    let r = Either::<u8, char>::Right('r');
    println!("{}", r.show());

    let mut list = List::new();
    list.push_front("c");
    list.push_front("b");
    list.push_front("a");
    println!("{:?} {}", list.to_vec(), list.size);
    println!("{:?} {:?}", list.pop_front(), list.to_vec());
    let mut numbers: List<i32> = List::new();
    println!("{:?}", numbers.pop_front());
    numbers.push_front(5);
    println!("{:?} {}", numbers.pop_front(), numbers.size);

    println!("{:?} {:?}", checked_half(8), checked_half(7));
    println!("{:?}", columns(&vec![vec![1, 2, 3], vec![4, 5, 6]]));
    println!("{:?}", columns(&vec![vec!['a', 'b']]));

    let door = Door::new("cellar");
    println!("{}", door.plate());
    let door = door.open().shut().open();
    println!("{}", door.plate());

    let first: Id<Order> = Id { number: 1, kind: PhantomData };
    let again = first;
    let who = Id::<Customer> { number: 1, kind: PhantomData };
    println!("{} {} {}", order_line(first), customer_line(who), first == again);
    let marker: PhantomData<u8> = PhantomData;
    println!("{:?}", marker);
}
