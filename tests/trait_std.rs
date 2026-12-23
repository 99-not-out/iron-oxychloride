// The standard library's traits, implemented for your own types: Display and
// Debug, operators, comparison, Clone, Default, From/Into, FromStr, TryFrom,
// Iterator, Index, and trait objects of them.

use std::cmp::Ordering;
use std::convert::TryFrom;
use std::fmt;
use std::ops::{Add, AddAssign, Div, Index, IndexMut, Mul, Neg, Not, Sub};
use std::str::FromStr;

// ------------------------------------------------------------ Display, Debug

struct Account {
    owner: &'static str,
    balance: f32,
    rate: f32,
}

// a sign chosen by hand, a precision, and characters outside ASCII
impl fmt::Display for Account {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        let sign = if self.balance < 0.0 { '-' } else { '+' };
        let trend = if self.rate < 0.0 { '↓' } else { '↑' };
        write!(f, "{} {}{:.2}€ {}{:.1}%", self.owner, sign, self.balance.abs(), trend, self.rate.abs())
    }
}

struct Route(Vec<&'static str>);

// `?` inside fmt, and more than one way out of it
impl fmt::Display for Route {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        if self.0.is_empty() {
            return write!(f, "(nowhere)");
        }
        for (leg, stop) in self.0.iter().enumerate() {
            if leg > 0 {
                write!(f, " -> ")?;
            }
            write!(f, "{}.{}", leg + 1, stop)?;
        }
        Ok(())
    }
}

#[derive(Debug, Clone, Copy, PartialEq)]
enum Suit {
    Hearts,
    Spades,
}

impl fmt::Display for Suit {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        let symbol = match self {
            Suit::Hearts => "♥",
            Suit::Spades => "♠",
        };
        f.write_str(symbol)
    }
}

struct Card {
    rank: u8,
    suit: Suit,
}

impl fmt::Display for Card {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        // one Display in terms of another
        write!(f, "{}{}", self.rank, self.suit)
    }
}

impl fmt::Debug for Card {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        write!(f, "Card<{} of {:?}>", self.rank, self.suit)
    }
}

struct Tag(String);

impl fmt::Display for Tag {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        // pad() honours width and alignment; write! does not
        f.pad(&self.0)
    }
}

#[derive(Debug)]
struct Hand {
    cards: Vec<Card>,
    best: Option<Card>,
}

fn label(x: &dyn fmt::Display) -> String {
    format!("<{}>", x)
}

fn show_all(items: &[Box<dyn fmt::Display>]) -> String {
    let mut out = String::new();
    for item in items {
        out.push_str(&item.to_string());
        out.push(' ');
    }
    out
}

fn banner(x: impl fmt::Display) -> String {
    format!("*** {} ***", x)
}

fn inspect(x: &dyn fmt::Debug) -> String {
    format!("{:?}", x)
}

fn formatting() {
    println!("formatting:");
    let savings = Account { owner: "ada", balance: 1234.5678, rate: 1.25 };
    println!("  {}", savings);
    println!("  {}", Account { owner: "bob", balance: -42.005, rate: -0.449 });
    println!("  {}", Route(vec!["home", "work", "gym"]));
    println!("  {} {}", Route(vec![]), Route(vec!["shop"]).to_string().len());

    let card = Card { rank: 7, suit: Suit::Spades };
    println!("  {} {:?} {} {:?}", card, card, Suit::Hearts, Suit::Hearts);
    let text = card.to_string();
    println!("  {} {}", text, text.chars().count());
    println!("  [{:>6}] [{:<6}] [{:^6}]", card, card, card);
    println!("  [{:>6}] [{:<6}] [{:^6}] [{:*^7}]", Tag("ab".to_string()), Tag("cd".to_string()), Tag("ef".to_string()), Tag("g".to_string()));

    let hand = Hand {
        cards: vec![Card { rank: 2, suit: Suit::Hearts }, Card { rank: 10, suit: Suit::Spades }],
        best: Some(Card { rank: 10, suit: Suit::Spades }),
    };
    println!("  {:?}", hand);
    println!("{:#?}", hand);
    println!("  {:?}", (Card { rank: 1, suit: Suit::Hearts }, 5));

    println!("  {} {} {}", label(&card), label(&5), label(&"str"));
    println!("  {}", label(&String::from("owned")));
    let items: Vec<Box<dyn fmt::Display>> = vec![
        Box::new(1),
        Box::new(2.5),
        Box::new("three"),
        Box::new(Card { rank: 4, suit: Suit::Hearts }),
        Box::new(Suit::Spades),
        Box::new('c'),
        Box::new(true),
    ];
    println!("  {}", show_all(&items));
    println!("  {} {}", banner(card), banner(42));
    println!("  {} {} {}", inspect(&hand.cards), inspect(&Suit::Hearts), inspect(&"q"));
}

// ------------------------------------------------------------------ operators

#[derive(Debug, Clone, Copy, PartialEq)]
struct V2 {
    x: f64,
    y: f64,
}

impl Add for V2 {
    type Output = V2;
    fn add(self, other: V2) -> V2 {
        V2 { x: self.x + other.x, y: self.y + other.y }
    }
}

impl Sub for V2 {
    type Output = Self;
    fn sub(self, other: Self) -> Self::Output {
        V2 { x: self.x - other.x, y: self.y - other.y }
    }
}

impl Mul<f64> for V2 {
    type Output = V2;
    fn mul(self, k: f64) -> V2 {
        V2 { x: self.x * k, y: self.y * k }
    }
}

// dot product: the same operator, another right-hand side
impl Mul<V2> for V2 {
    type Output = f64;
    fn mul(self, other: V2) -> f64 {
        self.x * other.x + self.y * other.y
    }
}

impl Mul<V2> for f64 {
    type Output = V2;
    fn mul(self, v: V2) -> V2 {
        V2 { x: self * v.x, y: self * v.y }
    }
}

impl Neg for V2 {
    type Output = V2;
    fn neg(self) -> V2 {
        V2 { x: -self.x, y: -self.y }
    }
}

impl AddAssign for V2 {
    fn add_assign(&mut self, other: V2) {
        self.x += other.x;
        self.y += other.y;
    }
}

impl fmt::Display for V2 {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        write!(f, "({}, {})", self.x, self.y)
    }
}

#[derive(Debug, PartialEq, Clone, Copy)]
enum Bit {
    Zero,
    One,
}

impl Not for Bit {
    type Output = Bit;
    fn not(self) -> Bit {
        match self {
            Bit::Zero => Bit::One,
            Bit::One => Bit::Zero,
        }
    }
}

struct Distance(f64);
struct Duration(f64);

#[derive(Debug)]
struct Speed(f64);

// two different types in, a third one out
impl Div<Duration> for Distance {
    type Output = Speed;
    fn div(self, time: Duration) -> Speed {
        Speed(self.0 / time.0)
    }
}

struct Grid {
    cells: Vec<i32>,
    cols: usize,
}

impl Index<(usize, usize)> for Grid {
    type Output = i32;
    fn index(&self, at: (usize, usize)) -> &i32 {
        &self.cells[at.0 * self.cols + at.1]
    }
}

impl IndexMut<(usize, usize)> for Grid {
    fn index_mut(&mut self, at: (usize, usize)) -> &mut i32 {
        &mut self.cells[at.0 * self.cols + at.1]
    }
}

struct Names {
    list: Vec<String>,
}

impl Index<usize> for Names {
    type Output = String;
    fn index(&self, i: usize) -> &String {
        &self.list[i]
    }
}

fn operators() {
    println!("operators:");
    let a = V2 { x: 1.0, y: 2.0 };
    let b = V2 { x: 0.5, y: -1.0 };
    println!("  {} {} {}", a + b, a - b, -a);
    println!("  {} {} {}", a * 3.0, 2.0 * b, a * b);
    println!("  {}", (a + b) * 2.0 - a);
    let mut c = a;
    c += b;
    c += V2 { x: 10.0, y: 10.0 };
    println!("  {} {:?} {}", c, a, a == V2 { x: 1.0, y: 2.0 });
    let sum = vec![a, b, c].into_iter().fold(V2 { x: 0.0, y: 0.0 }, |acc, v| acc + v);
    println!("  {}", sum);
    println!("  {:?} {:?} {:?}", !Bit::Zero, !Bit::One, !!Bit::One);
    println!("  {:?}", Distance(100.0) / Duration(8.0));

    let mut g = Grid { cells: vec![1, 2, 3, 4, 5, 6], cols: 3 };
    println!("  {} {} {}", g[(0, 0)], g[(1, 2)], g[(0, 1)] + g[(1, 1)]);
    g[(1, 0)] = 40;
    g[(0, 2)] += 100;
    println!("  {:?}", g.cells);
    let names = Names { list: vec!["ann".to_string(), "bob".to_string()] };
    println!("  {} {}", names[1], names[0].len());
}

// ---------------------------------------------------- equality and ordering

#[derive(Debug, Clone)]
struct Version {
    major: u32,
    minor: u32,
    label: String,
}

// the label does not count
impl PartialEq for Version {
    fn eq(&self, other: &Self) -> bool {
        self.major == other.major && self.minor == other.minor
    }
}

impl Eq for Version {}

impl PartialOrd for Version {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}

impl Ord for Version {
    fn cmp(&self, other: &Self) -> Ordering {
        self.major.cmp(&other.major).then(self.minor.cmp(&other.minor))
    }
}

fn v(major: u32, minor: u32, label: &str) -> Version {
    Version { major, minor, label: label.to_string() }
}

#[derive(Debug, PartialEq, PartialOrd, Clone, Copy)]
enum Level {
    Low,
    Mid,
    High,
}

#[derive(Debug, PartialEq, PartialOrd)]
struct Reading {
    level: Level,
    value: f64,
}

#[derive(Debug, PartialEq, Eq, PartialOrd, Ord, Clone, Copy)]
enum Shape {
    Dot,
    Line(u32),
    Box { w: u32, h: u32 },
}

// a comparison with another type
struct Meters(f64);

impl PartialEq<f64> for Meters {
    fn eq(&self, other: &f64) -> bool {
        self.0 == *other
    }
}

fn comparing() {
    println!("comparing:");
    let a = v(1, 2, "stable");
    let b = v(1, 2, "nightly");
    let c = v(1, 10, "beta");
    println!("  {} {} {}", a == b, a != b, a == c);
    println!("  {} {} {} {}", a < c, a <= b, c > b, a >= c);
    println!("  {:?} {:?}", a.cmp(&c), c.partial_cmp(&a));
    println!("  {}", a.clone().max(c.clone()).label);
    let mut all = vec![v(2, 0, "c"), v(1, 10, "b"), v(1, 2, "a"), v(0, 9, "z")];
    all.sort();
    println!("  {:?}", all.iter().map(|x| x.label.as_str()).collect::<Vec<_>>());
    println!("  {}", all.contains(&v(2, 0, "whatever")));
    println!("  {:?}", all.iter().max().map(|x| x.label.clone()));
    println!("  {}", vec![v(1, 1, "x")] == vec![v(1, 1, "y")]);
    println!("  {}", Some(v(3, 0, "p")) == Some(v(3, 0, "q")));
    assert_eq!(v(4, 4, "left"), v(4, 4, "right"));
    assert_ne!(a, c);

    println!("  {} {} {}", Level::Low < Level::High, Level::High <= Level::Mid, Level::Mid >= Level::Mid);
    let r1 = Reading { level: Level::Mid, value: 2.5 };
    let r2 = Reading { level: Level::Mid, value: 3.5 };
    let r3 = Reading { level: Level::Low, value: 9.0 };
    println!("  {} {} {}", r1 < r2, r1 < r3, r3 < r1);
    let mut shapes = vec![
        Shape::Box { w: 2, h: 1 },
        Shape::Line(5),
        Shape::Dot,
        Shape::Box { w: 1, h: 9 },
        Shape::Line(2),
    ];
    shapes.sort();
    println!("  {:?}", shapes);
    println!("  {:?} {:?}", shapes.iter().max(), Shape::Line(1).cmp(&Shape::Dot));
    println!("  {} {}", Shape::Line(3) < Shape::Line(4), Shape::Dot >= Shape::Box { w: 0, h: 0 });
    println!("  {} {}", Meters(2.5) == 2.5, Meters(1.0) != 1.0);
}

// ---------------------------------------- Clone, Default, From, Into, FromStr

#[derive(Debug)]
struct Ticket {
    id: u32,
    copies: u32,
}

impl Clone for Ticket {
    fn clone(&self) -> Self {
        Ticket { id: self.id, copies: self.copies + 1 }
    }
}

#[derive(Debug, Default, Clone, PartialEq)]
struct Settings {
    verbose: bool,
    level: u8,
    name: String,
    tags: Vec<String>,
    ratio: f64,
    limit: Option<u32>,
}

#[derive(Debug)]
struct Server {
    host: String,
    port: u16,
    settings: Settings,
}

impl Default for Server {
    fn default() -> Self {
        Server { host: "localhost".to_string(), port: 8080, settings: Settings::default() }
    }
}

#[derive(Debug, Default, PartialEq)]
enum Mode {
    Fast,
    #[default]
    Normal,
    Slow,
}

#[derive(Debug, PartialEq)]
struct Celsius(f64);

#[derive(Debug, PartialEq)]
struct Fahrenheit(f64);

impl From<Celsius> for Fahrenheit {
    fn from(c: Celsius) -> Self {
        Fahrenheit(c.0 * 9.0 / 5.0 + 32.0)
    }
}

#[derive(Debug)]
struct Point {
    x: i32,
    y: i32,
}

impl From<(i32, i32)> for Point {
    fn from(pair: (i32, i32)) -> Self {
        Point { x: pair.0, y: pair.1 }
    }
}

impl From<i32> for Point {
    fn from(n: i32) -> Point {
        Point { x: n, y: n }
    }
}

impl From<Point> for String {
    fn from(p: Point) -> String {
        format!("{};{}", p.x, p.y)
    }
}

#[derive(Debug, PartialEq)]
struct Rgb {
    r: u8,
    g: u8,
    b: u8,
}

impl FromStr for Rgb {
    type Err = String;

    fn from_str(s: &str) -> Result<Self, Self::Err> {
        let parts: Vec<&str> = s.split(',').collect();
        if parts.len() != 3 {
            return Err(format!("expected 3 parts, found {}", parts.len()));
        }
        let mut out = [0u8; 3];
        for (i, part) in parts.iter().enumerate() {
            match part.trim().parse::<u8>() {
                Ok(n) => out[i] = n,
                Err(e) => return Err(format!("bad component {:?}: {}", part, e)),
            }
        }
        Ok(Rgb { r: out[0], g: out[1], b: out[2] })
    }
}

#[derive(Debug, PartialEq)]
struct Percent(u8);

impl TryFrom<i32> for Percent {
    type Error = String;

    fn try_from(n: i32) -> Result<Self, Self::Error> {
        if n < 0 {
            Err(format!("{} is below zero", n))
        } else if n > 100 {
            Err(format!("{} is over a hundred", n))
        } else {
            Ok(Percent(n as u8))
        }
    }
}

fn describe(p: impl Into<Point>) -> String {
    let p: Point = p.into();
    format!("point {} {}", p.x, p.y)
}

fn converting() {
    println!("converting:");
    let t = Ticket { id: 1, copies: 0 };
    let t2 = t.clone();
    let t3 = t2.clone();
    println!("  {:?} {:?} {:?}", t, t2, t3);
    let batch = vec![Ticket { id: 5, copies: 0 }, Ticket { id: 6, copies: 10 }];
    println!("  {:?}", batch.clone());
    println!("  {:?}", Some(Ticket { id: 9, copies: 1 }).clone());

    let s = Settings::default();
    println!("  {:?}", s);
    let custom = Settings { level: 3, name: "x".to_string(), ..Default::default() };
    println!("  {:?} {}", custom, custom == s);
    let server: Server = Default::default();
    println!("  {:?}", server);
    println!("  {:?} {:?}", Mode::default(), Mode::default() == Mode::Normal);
    let n: i32 = Default::default();
    let text = String::default();
    let maybe: Option<Settings> = None;
    println!("  {} {:?} {}", n, text, maybe.unwrap_or_default().level);

    let boiling: Fahrenheit = Celsius(100.0).into();
    println!("  {:?} {:?}", boiling, Fahrenheit::from(Celsius(-40.0)));
    let p = Point::from((3, 4));
    let q: Point = 7.into();
    let r: Point = (1, 2).into();
    println!("  {:?} {:?} {:?}", p, q, r);
    let as_text: String = p.into();
    println!("  {} {}", as_text, String::from(Point { x: 0, y: 0 }));
    println!("  {} {}", describe((5, 6)), describe(9));
    let wide: i64 = 5i32.into();
    let real: f64 = 3i32.into();
    let owned: String = "lit".into();
    println!("  {} {} {}", wide, real, owned);

    println!("  {:?}", "255, 128,0".parse::<Rgb>());
    println!("  {:?}", "1,2".parse::<Rgb>());
    println!("  {:?}", Rgb::from_str("1,x,3"));
    let parsed: Rgb = "9,8,7".parse().unwrap();
    let again: Result<Rgb, String> = "300,0,0".parse();
    println!("  {:?} {}", parsed, again.is_err());

    println!("  {:?} {:?} {:?}", Percent::try_from(80), Percent::try_from(101), Percent::try_from(-3));
    let half: Result<Percent, String> = 50.try_into();
    println!("  {:?} {}", half, half == Ok(Percent(50)));
}

// ------------------------------------------------------------------ Iterator

struct Countdown {
    n: u32,
}

impl Iterator for Countdown {
    type Item = u32;

    fn next(&mut self) -> Option<u32> {
        if self.n == 0 {
            None
        } else {
            self.n -= 1;
            Some(self.n + 1)
        }
    }
}

// never runs out: 1, 3, 6, 10, 15, ...
struct Triangles {
    step: u64,
    total: u64,
}

impl Iterator for Triangles {
    type Item = u64;

    fn next(&mut self) -> Option<Self::Item> {
        self.step += 1;
        self.total += self.step;
        Some(self.total)
    }
}

fn triangles() -> Triangles {
    Triangles { step: 0, total: 0 }
}

struct Words {
    text: String,
    pos: usize,
}

impl Iterator for Words {
    type Item = String;

    fn next(&mut self) -> Option<String> {
        let rest = &self.text[self.pos..];
        let rest = rest.trim_start();
        if rest.is_empty() {
            return None;
        }
        let start = self.text.len() - rest.len();
        let len = rest.find(' ').unwrap_or(rest.len());
        self.pos = start + len;
        Some(rest[..len].to_string())
    }
}

fn total(it: impl Iterator<Item = u32>) -> u32 {
    let mut sum = 0;
    for x in it {
        sum += x;
    }
    sum
}

fn evens_up_to(limit: u32) -> impl Iterator<Item = u32> {
    (0..limit).filter(|n| n % 2 == 0)
}

fn boxed(n: u32) -> Box<dyn Iterator<Item = u32>> {
    Box::new(Countdown { n })
}

fn iterating() {
    println!("iterating:");
    let mut c = Countdown { n: 3 };
    println!("  {:?} {:?} {:?} {:?} {:?}", c.next(), c.next(), c.next(), c.next(), c.next());
    for x in (Countdown { n: 3 }) {
        print!("  {}", x);
    }
    println!();
    let squares: Vec<u32> = Countdown { n: 5 }.map(|x| x * x).collect();
    println!("  {:?}", squares);
    println!("  {}", Countdown { n: 10 }.filter(|x| x % 3 == 0).sum::<u32>());
    println!("  {:?}", triangles().take(10).collect::<Vec<_>>());
    println!("  {:?}", triangles().skip(10).step_by(5).take(3).collect::<Vec<u64>>());
    println!("  {:?}", triangles().take_while(|&x| x < 30).last());
    println!("  {:?}", triangles().zip(Countdown { n: 3 }).collect::<Vec<_>>());
    println!("  {:?}", Countdown { n: 4 }.enumerate().map(|(i, x)| i as u32 * x).max());

    let mut it = Countdown { n: 6 };
    let first_two: Vec<u32> = it.by_ref().take(2).collect();
    let rest: Vec<u32> = it.collect();
    println!("  {:?} {:?}", first_two, rest);

    let mut left = Countdown { n: 4 };
    while let Some(x) = left.next() {
        if x == 2 {
            break;
        }
    }
    println!("  {} left", left.count());

    let words = Words { text: "  the quick  brown fox ".to_string(), pos: 0 };
    println!("  {:?}", words.map(|w| w.len()).collect::<Vec<_>>());
    println!("  {} {}", total(Countdown { n: 4 }), total(vec![1, 2, 3].into_iter()));
    println!("  {:?} {}", evens_up_to(9).collect::<Vec<_>>(), total(evens_up_to(7)));
    println!("  {:?}", boxed(3).map(|x| x + 1).collect::<Vec<_>>());
}

fn main() {
    formatting();
    operators();
    comparing();
    converting();
    iterating();
}
