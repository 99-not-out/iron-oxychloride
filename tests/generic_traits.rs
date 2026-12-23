// Traits and generics together: bounds, impls for generic types, blanket
// impls, traits with type parameters, associated types, `impl Trait`.
use std::cmp::Ordering;
use std::fmt::{self, Debug, Display};
use std::ops::{Add, AddAssign, Index, Mul};
use std::str::FromStr;

// ------------------------------------------------ a trait for a generic type

trait Labelled {
    fn label(&self) -> String;
    fn shout(&self) -> String {
        self.label().to_uppercase()
    }
}

struct Tin<T> {
    inside: T,
}

impl<T: Display> Labelled for Tin<T> {
    fn label(&self) -> String {
        format!("a tin of {}", self.inside)
    }
}

impl<T: Display> fmt::Display for Tin<T> {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        write!(f, "[{}]", self.inside)
    }
}

struct Kettle;

impl Labelled for Kettle {
    fn label(&self) -> String {
        "a kettle".to_string()
    }
}

fn announce<T: Labelled>(thing: &T) -> String {
    format!("Here is {}!", thing.label())
}

fn announce_all<T>(things: &[T]) -> Vec<String>
where
    T: Labelled,
{
    let mut out = Vec::new();
    for thing in things {
        out.push(thing.shout());
    }
    out
}

fn heaviest<'a, L: Labelled>(things: &'a [L]) -> &'a L {
    let mut best = &things[0];
    for thing in things {
        if thing.label().len() > best.label().len() {
            best = thing;
        }
    }
    best
}

// ------------------------------------------------------------ blanket impls

trait Loud {
    fn loud(&self) -> String;
}

impl<T: Display> Loud for T {
    fn loud(&self) -> String {
        format!("{}!", self).to_uppercase()
    }
}

// -------------------------------------------- a trait with a type parameter

trait Convert<Target> {
    fn convert(&self) -> Target;
}

struct Minutes(u32);
struct Hours(f64);

impl Convert<Hours> for Minutes {
    fn convert(&self) -> Hours {
        Hours(self.0 as f64 / 60.0)
    }
}

impl Convert<String> for Minutes {
    fn convert(&self) -> String {
        format!("{}h{:02}", self.0 / 60, self.0 % 60)
    }
}

fn convert_twice<A, B>(a: &A) -> (B, B)
where
    A: Convert<B>,
{
    (a.convert(), a.convert())
}

// --------------------------------------------------------- associated types

trait Deck {
    type Card;
    fn top(&self) -> Self::Card;
    fn size(&self) -> usize;
    fn is_spent(&self) -> bool {
        self.size() == 0
    }
}

struct Words {
    cards: Vec<String>,
}

impl Deck for Words {
    type Card = String;
    fn top(&self) -> String {
        self.cards[0].clone()
    }
    fn size(&self) -> usize {
        self.cards.len()
    }
}

struct Numbers(Vec<i64>);

impl Deck for Numbers {
    type Card = i64;
    fn top(&self) -> i64 {
        self.0[0]
    }
    fn size(&self) -> usize {
        self.0.len()
    }
}

struct Pile<T> {
    cards: Vec<T>,
}

impl<T: Clone> Deck for Pile<T> {
    type Card = Option<T>;
    fn top(&self) -> Option<T> {
        self.cards.first().cloned()
    }
    fn size(&self) -> usize {
        self.cards.len()
    }
}

fn report<D: Deck>(deck: &D) -> String
where
    D::Card: Debug,
{
    format!("{} cards, top {:?}, spent {}", deck.size(), deck.top(), deck.is_spent())
}

fn top_of<D: Deck>(deck: &D) -> D::Card {
    deck.top()
}

// ------------------------------------- calling through the type: T::mint()

trait Coin {
    const PENCE: u32;
    fn mint() -> Self;
    fn grams(&self) -> f64;
    fn name() -> String {
        format!("{}p piece", Self::PENCE)
    }
}

#[derive(Debug)]
struct Tenpence(f64);
#[derive(Debug)]
struct Pound {
    grams: f64,
}

impl Coin for Tenpence {
    const PENCE: u32 = 10;
    fn mint() -> Self {
        Tenpence(6.5)
    }
    fn grams(&self) -> f64 {
        self.0
    }
}

impl Coin for Pound {
    const PENCE: u32 = 100;
    fn mint() -> Self {
        Pound { grams: 8.75 }
    }
    fn grams(&self) -> f64 {
        self.grams
    }
    fn name() -> String {
        "pound coin".to_string()
    }
}

fn roll_weight<C: Coin>(coins: u32) -> f64 {
    C::mint().grams() * coins as f64
}

fn value_of<C: Coin>(_coin: &C, count: u32) -> u32 {
    C::PENCE * count
}

fn about<C: Coin + Debug>() -> String {
    let coin = C::mint();
    format!("{} {:?} worth {}", C::name(), coin, C::PENCE)
}

// ------------------------------------------ impls for built-in generic types

trait Digest {
    fn digest(&self) -> String;
}

impl<T: Display> Digest for Vec<T> {
    fn digest(&self) -> String {
        let mut parts = Vec::new();
        for item in self {
            parts.push(format!("{}", item));
        }
        format!("[{}]", parts.join("; "))
    }
}

impl<T: Digest> Digest for Option<T> {
    fn digest(&self) -> String {
        match self {
            Some(inner) => format!("some {}", inner.digest()),
            None => "nothing".to_string(),
        }
    }
}

impl<A: Display, B: Display> Digest for (A, B) {
    fn digest(&self) -> String {
        format!("<{} & {}>", self.0, self.1)
    }
}

// ---------------------------------------------------------------- operators

#[derive(Debug, Clone, Copy, PartialEq)]
struct Span<T> {
    start: T,
    len: T,
}

impl<T: Add<Output = T>> Add for Span<T> {
    type Output = Span<T>;
    fn add(self, other: Span<T>) -> Span<T> {
        Span { start: self.start + other.start, len: self.len + other.len }
    }
}

fn total<T: Add<Output = T> + Copy>(items: &[T], zero: T) -> T {
    let mut sum = zero;
    for &item in items {
        sum = sum + item;
    }
    sum
}

fn scale<T: Mul<Output = T> + Copy>(items: &[T], by: T) -> Vec<T> {
    items.iter().map(|&x| x * by).collect()
}

fn accumulate<T: AddAssign + Default + Copy>(items: &[T]) -> T {
    let mut sum = T::default();
    for &item in items {
        sum += item;
    }
    sum
}

struct Rack<T> {
    items: Vec<T>,
}

impl<T> Default for Rack<T> {
    fn default() -> Self {
        Rack { items: Vec::new() }
    }
}

impl<T> Index<usize> for Rack<T> {
    type Output = T;
    fn index(&self, at: usize) -> &T {
        &self.items[at]
    }
}

// ------------------------------------------- Default, From, Into, Iterator

trait Named {
    fn name(&self) -> String;
}

#[derive(Debug, Clone, Default, PartialEq)]
struct Tagged<T> {
    tag: String,
    value: T,
}

impl<T: Debug> Named for Tagged<T> {
    fn name(&self) -> String {
        format!("{}:{:?}", self.tag, self.value)
    }
}

impl<T> From<T> for Tagged<T> {
    fn from(value: T) -> Self {
        Tagged { tag: "auto".to_string(), value }
    }
}

fn print_all(things: &[Box<dyn Named>]) {
    for thing in things {
        println!("{}", thing.name());
    }
}

struct Countdown<T> {
    left: u32,
    item: T,
}

impl<T: Clone> Iterator for Countdown<T> {
    type Item = (u32, T);
    fn next(&mut self) -> Option<(u32, T)> {
        if self.left == 0 {
            None
        } else {
            self.left -= 1;
            Some((self.left, self.item.clone()))
        }
    }
}

// ------------------------------------------------- comparing and converting

#[derive(Debug, Clone, PartialEq, PartialOrd)]
struct Ranked<T> {
    rank: u32,
    item: T,
}

fn middle<T: Ord + Clone>(a: T, b: T, c: T) -> T {
    let mut all = vec![a, b, c];
    all.sort();
    all[1].clone()
}

fn compare<T: PartialOrd>(a: &T, b: &T) -> &'static str {
    match a.partial_cmp(b) {
        Some(Ordering::Less) => "less",
        Some(Ordering::Greater) => "greater",
        Some(Ordering::Equal) => "equal",
        None => "unordered",
    }
}

fn parse_all<T: FromStr>(texts: &[&str]) -> Vec<Option<T>> {
    let mut out = Vec::new();
    for text in texts {
        out.push(text.parse::<T>().ok());
    }
    out
}

fn widen<T: Into<i64>>(x: T) -> i64 {
    x.into() * 2
}

fn from_small<T: From<u8> + Debug>(n: u8) -> String {
    format!("{:?}", T::from(n))
}

fn shown<T: ?Sized + Debug>(value: &T) -> String {
    format!("{:?}", value)
}

// --------------------------------------------- a recursive type with bounds

enum Tree<T> {
    Leaf(T),
    Fork(Box<Tree<T>>, Box<Tree<T>>),
}

impl<T: Display> fmt::Display for Tree<T> {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        match self {
            Tree::Leaf(value) => write!(f, "{}", value),
            Tree::Fork(left, right) => write!(f, "({} {})", left, right),
        }
    }
}

impl<T: Copy + Into<f64>> Tree<T> {
    fn sum(&self) -> f64 {
        match self {
            Tree::Leaf(value) => (*value).into(),
            Tree::Fork(left, right) => left.sum() + right.sum(),
        }
    }
}

// ------------------------------------------------- closures and `impl Trait`

fn apply_twice<F>(f: F, x: i32) -> i32
where
    F: Fn(i32) -> i32,
{
    f(f(x))
}

fn make_all<T, F: Fn(usize) -> T>(n: usize, make: F) -> Vec<T> {
    let mut out = Vec::new();
    for i in 0..n {
        out.push(make(i));
    }
    out
}

fn keep<T: Clone, P: Fn(&T) -> bool>(items: &[T], wanted: P) -> Vec<T> {
    let mut out = Vec::new();
    for item in items {
        if wanted(item) {
            out.push(item.clone());
        }
    }
    out
}

fn fold_all<T, A, F>(items: Vec<T>, start: A, step: F) -> A
where
    F: Fn(A, T) -> A,
{
    let mut acc = start;
    for item in items {
        acc = step(acc, item);
    }
    acc
}

struct Memo<F: Fn(u64) -> u64> {
    compute: F,
    last: Option<(u64, u64)>,
    hits: u32,
}

impl<F: Fn(u64) -> u64> Memo<F> {
    fn new(compute: F) -> Memo<F> {
        Memo { compute, last: None, hits: 0 }
    }

    fn get(&mut self, n: u64) -> u64 {
        if let Some((arg, value)) = self.last {
            if arg == n {
                self.hits += 1;
                return value;
            }
        }
        let value = (self.compute)(n);
        self.last = Some((n, value));
        value
    }
}

fn greet(thing: &impl Labelled) -> String {
    format!("hello, {}", thing.label())
}

fn exclaim(thing: impl Display) -> String {
    format!("{}!", thing)
}

fn both(a: impl Debug, b: impl Debug) -> String {
    format!("{:?} & {:?}", a, b)
}

fn evens(limit: u32) -> impl Iterator<Item = u32> {
    (0..limit).filter(|n| n % 2 == 0)
}

fn adder(by: i32) -> impl Fn(i32) -> i32 {
    move |x| x + by
}

fn twice<T>(f: impl Fn(T) -> T, x: T) -> T {
    f(f(x))
}

fn bracketed<T: Display>(value: T) -> impl Display {
    format!("[{}]", value)
}

fn compose<A, B, C>(f: impl Fn(A) -> B, g: impl Fn(B) -> C) -> impl Fn(A) -> C {
    move |x| g(f(x))
}

fn total_of<I: Iterator<Item = i32>>(numbers: I) -> i32 {
    let mut sum = 0;
    for n in numbers {
        sum += n;
    }
    sum
}

fn show_all<I>(things: I) -> String
where
    I: Iterator,
    I::Item: Debug,
{
    let mut out = String::new();
    for thing in things {
        out.push_str(&format!("<{:?}>", thing));
    }
    out
}

fn longest_word<T: IntoIterator<Item = String>>(words: T) -> String {
    let mut best = String::new();
    for word in words {
        if word.len() > best.len() {
            best = word;
        }
    }
    best
}

fn main() {
    let beans = Tin { inside: "beans" };
    let sevens = Tin { inside: 777 };
    println!("{}", beans.label());
    println!("{}", sevens.shout());
    println!("{} {}", beans, sevens);
    println!("{}", announce(&beans));
    println!("{}", announce(&Kettle));
    println!("{:?}", announce_all(&[Tin { inside: 1.5 }, Tin { inside: 2.5 }]));
    println!("{}", heaviest(&[Tin { inside: "tea" }, Tin { inside: "treacle" }]).inside);

    println!("{} {} {}", 7.loud(), "psst".loud(), 2.5.loud());

    let film = Minutes(135);
    let hours: Hours = film.convert();
    let text: String = film.convert();
    println!("{} {}", hours.0, text);
    let (x, y): (String, String) = convert_twice(&film);
    println!("{} {}", x, y);

    let words = Words { cards: vec!["ace".to_string(), "jack".to_string()] };
    let numbers = Numbers(vec![40, 2]);
    println!("{}", report(&words));
    println!("{}", report(&numbers));
    println!("{}", top_of(&numbers) + 2);
    println!("{}", top_of(&words).len());
    println!("{}", report(&Pile { cards: vec!['k', 'q'] }));
    let empty: Pile<f64> = Pile { cards: vec![] };
    println!("{}", report(&empty));

    println!("{} {}", roll_weight::<Tenpence>(10), roll_weight::<Pound>(4));
    println!("{} {}", value_of(&Tenpence(6.5), 3), value_of(&Pound { grams: 8.75 }, 3));
    println!("{}", about::<Tenpence>());
    println!("{}", about::<Pound>());

    println!("{}", vec![1, 2, 3].digest());
    println!("{}", vec!["a", "b"].digest());
    println!("{}", Some(vec![1.5]).digest());
    let none: Option<Vec<char>> = None;
    println!("{}", none.digest());
    println!("{}", (1, "one").digest());

    let a = Span { start: 1, len: 4 };
    let b = Span { start: 10, len: 2 };
    println!("{:?}", a + b);
    println!("{:?}", Span { start: 0.5, len: 0.25 } + Span { start: 1.0, len: 1.0 });
    println!("{}", total(&[1, 2, 3], 0));
    println!("{}", total(&[0.5, 0.25], 0.0));
    println!("{:?}", total(&[a, b, a], Span { start: 0, len: 0 }));
    println!("{:?} {:?}", scale(&[1, 2, 3], 3), scale(&[0.5], 4.0));
    println!("{} {}", accumulate(&[1u8, 2, 3]), accumulate(&[0.25, 0.5]));
    let mut rack: Rack<&str> = Rack::default();
    rack.items.push("atlas");
    rack.items.push("novel");
    println!("{} {}", rack[1], rack[0].len());

    let t: Tagged<i32> = Tagged::default();
    println!("{:?}", t);
    let u = Tagged::from(2.5);
    let v: Tagged<&str> = "hi".into();
    println!("{:?} {:?}", u, v);
    println!("{} {}", u.name(), v.name());
    let boxed: Vec<Box<dyn Named>> = vec![Box::new(u.clone()), Box::new(Tagged::from('c'))];
    print_all(&boxed);
    println!("{}", u == Tagged::from(2.5));
    let nested = Tagged { tag: "outer".to_string(), value: Tagged::from(vec![Some(1), None]) };
    println!("{:?}", nested);

    for (left, item) in (Countdown { left: 2, item: "go" }) {
        println!("{} {}", left, item);
    }
    let all: Vec<(u32, char)> = Countdown { left: 3, item: 'z' }.collect();
    println!("{:?}", all);
    println!("{}", Countdown { left: 4, item: 1.5 }.map(|(n, x)| n as f64 * x).sum::<f64>());

    let gold = Ranked { rank: 1, item: "gold" };
    let silver = Ranked { rank: 2, item: "silver" };
    println!("{} {} {:?}", gold < silver, gold == gold.clone(), compare(&silver, &gold));
    let mut podium = vec![silver.clone(), gold.clone()];
    podium.sort_by(|x, y| x.partial_cmp(y).unwrap());
    println!("{:?}", podium);
    println!("{} {}", middle(3, 1, 2), middle("pear", "fig", "apple"));
    println!("{} {} {}", compare(&1, &2), compare(&2.5, &2.5), compare(&f64::NAN, &1.0));
    println!("{:?}", parse_all::<i32>(&["12", "x", "-4"]));
    println!("{:?}", parse_all::<f64>(&["1.5", "?"]));
    println!("{} {}", widen(7u8), widen(-3i32));
    println!("{} {}", from_small::<u64>(9), from_small::<f64>(2));
    println!("{} {}", shown("text"), shown(&[1, 2][..]));

    let tree = Tree::Fork(
        Box::new(Tree::Leaf(1.5f32)),
        Box::new(Tree::Fork(Box::new(Tree::Leaf(2.0)), Box::new(Tree::Leaf(0.25)))),
    );
    println!("{} {}", tree, tree.sum());
    println!("{}", Tree::Leaf(7u8).sum());

    println!("{}", apply_twice(|n| n * 3, 2));
    let offset = 10;
    println!("{}", apply_twice(move |n| n + offset, 1));
    println!("{:?}", make_all(3, |i| i * i));
    println!("{:?}", make_all(2, |i| format!("#{}", i)));
    println!("{:?}", keep(&[1, 8, 3, 9], |n| *n > 2));
    println!("{:?}", keep(&["a", "bcd", "ef"], |s| s.len() < 3));
    println!("{}", fold_all(vec![1, 2, 3], 0, |acc, n| acc + n));
    println!("{}", fold_all(vec!["x", "y"], String::new(), |acc, s| acc + s));
    let mut squares = Memo::new(|n| n * n);
    println!("{} {} {} {}", squares.get(4), squares.get(4), squares.get(5), squares.hits);

    println!("{} {}", greet(&beans), greet(&Kettle));
    println!("{} {}", exclaim("hey"), exclaim(42));
    println!("{}", both(1.5, "two"));
    let small: Vec<u32> = evens(9).collect();
    println!("{:?} {}", small, evens(100).count());
    let add_two = adder(2);
    println!("{} {}", add_two(5), twice(adder(10), 1));
    println!("{} {}", twice(|s: String| s + "!", String::from("hi")), bracketed(7));
    let shout_length = compose(|s: &str| s.len(), |n: usize| format!("{}!", n));
    println!("{}", shout_length("hello"));
    println!("{}", total_of(vec![1, 2, 3].into_iter()));
    println!("{}", total_of((1..5).map(|n| n * 10)));
    println!("{}", show_all([1.5, 2.5].iter()));
    println!("{}", show_all("ab".chars()));
    println!("{}", longest_word(vec!["a".to_string(), "abc".to_string(), "ab".to_string()]));
}
