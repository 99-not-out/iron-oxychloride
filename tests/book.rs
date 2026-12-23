// What a first Rust program does: a small calculator, comparisons, a struct
// with methods, slices, strings and bytes, sorting and counting.
use std::cmp::Ordering;

#[derive(Debug, Clone, PartialEq)]
enum Token {
    Num(f64),
    Op(char),
    LParen,
    RParen,
}

#[derive(Debug)]
enum CalcError {
    BadChar(char),
    BadNumber(String),
    Unbalanced,
    DivideByZero,
    Empty,
}

fn tokenize(src: &str) -> Result<Vec<Token>, CalcError> {
    let chars: Vec<char> = src.chars().collect();
    let mut tokens = Vec::new();
    let mut i = 0;
    while i < chars.len() {
        let c = chars[i];
        match c {
            ' ' => { i += 1; }
            '0'..='9' | '.' => {
                let start = i;
                while i < chars.len() && (chars[i].is_ascii_digit() || chars[i] == '.') {
                    i += 1;
                }
                let text: String = chars[start..i].iter().collect();
                let value = text.parse::<f64>().map_err(|_| CalcError::BadNumber(text.clone()))?;
                tokens.push(Token::Num(value));
            }
            '+' | '-' | '*' | '/' => { tokens.push(Token::Op(c)); i += 1; }
            '(' => { tokens.push(Token::LParen); i += 1; }
            ')' => { tokens.push(Token::RParen); i += 1; }
            other => return Err(CalcError::BadChar(other)),
        }
    }
    Ok(tokens)
}

fn precedence(op: char) -> u8 {
    match op {
        '+' | '-' => 1,
        '*' | '/' => 2,
        _ => 0,
    }
}

fn apply(op: char, a: f64, b: f64) -> Result<f64, CalcError> {
    match op {
        '+' => Ok(a + b),
        '-' => Ok(a - b),
        '*' => Ok(a * b),
        '/' if b == 0.0 => Err(CalcError::DivideByZero),
        '/' => Ok(a / b),
        _ => Err(CalcError::BadChar(op)),
    }
}

fn reduce(values: &mut Vec<f64>, op: char) -> Result<(), CalcError> {
    let b = values.pop().ok_or(CalcError::Empty)?;
    let a = values.pop().ok_or(CalcError::Empty)?;
    values.push(apply(op, a, b)?);
    Ok(())
}

fn evaluate(src: &str) -> Result<f64, CalcError> {
    let tokens = tokenize(src)?;
    let mut values: Vec<f64> = Vec::new();
    let mut ops: Vec<Token> = Vec::new();
    for token in tokens {
        match token {
            Token::Num(n) => values.push(n),
            Token::LParen => ops.push(token),
            Token::RParen => {
                loop {
                    match ops.pop() {
                        Some(Token::Op(op)) => reduce(&mut values, op)?,
                        Some(Token::LParen) => break,
                        _ => return Err(CalcError::Unbalanced),
                    }
                }
            }
            Token::Op(op) => {
                while let Some(Token::Op(top)) = ops.last() {
                    if precedence(*top) >= precedence(op) {
                        let top = *top;
                        ops.pop();
                        reduce(&mut values, top)?;
                    } else {
                        break;
                    }
                }
                ops.push(Token::Op(op));
            }
        }
    }
    while let Some(token) = ops.pop() {
        match token {
            Token::Op(op) => reduce(&mut values, op)?,
            _ => return Err(CalcError::Unbalanced),
        }
    }
    match values.len() {
        1 => Ok(values[0]),
        _ => Err(CalcError::Empty),
    }
}

fn trend(before: u32, after: u32) -> &'static str {
    match after.cmp(&before) {
        Ordering::Less => "falling",
        Ordering::Equal => "steady",
        Ordering::Greater => "rising",
    }
}

// a stretch of a number line, from `start` up to but not including `end`
struct Span {
    start: u32,
    end: u32,
}

impl Span {
    fn at(point: u32) -> Self {
        Self { start: point, end: point + 1 }
    }
    fn width(&self) -> u32 {
        self.end - self.start
    }
    fn covers(&self, other: &Span) -> bool {
        self.start <= other.start && other.end <= self.end
    }
    fn stretch(&mut self, by: u32) -> &mut Self {
        self.end += by;
        self
    }
}

// the gap between the smallest and the largest
fn spread(list: &[i32]) -> i32 {
    let (mut low, mut high) = (list[0], list[0]);
    for &item in list {
        if item < low {
            low = item;
        } else if item > high {
            high = item;
        }
    }
    high - low
}

// the last part of a path, found one byte at a time
fn file_name(path: &str) -> &str {
    let bytes = path.as_bytes();
    let mut start = 0;
    for (i, &byte) in bytes.iter().enumerate() {
        if byte == b'/' {
            start = i + 1;
        }
    }
    &path[start..]
}

fn without_extension(name: &str) -> &str {
    match name.rfind('.') {
        Some(dot) if dot > 0 => &name[0..dot],
        _ => &name[..],
    }
}

fn fahrenheit(celsius: f64) -> f64 {
    celsius * 9.0 / 5.0 + 32.0
}

fn nth_fib(n: u32) -> u64 {
    let (mut a, mut b) = (0u64, 1u64);
    for _ in 0..n {
        let next = a + b;
        a = b;
        b = next;
    }
    a
}

fn main() {
    for src in ["1 + 2 * 3", "(1 + 2) * 3", "10 / 4 - 1", "2 * (3 + 4) * 5", "1 / 0", "2 +", "(1 + 2", "3 $ 4", "1.5.2 + 1"] {
        match evaluate(src) {
            Ok(v) => println!("{} = {}", src, v),
            Err(e) => println!("{} -> {:?}", src, e),
        }
    }
    for after in [10, 90, 42] {
        println!("{}: {}", after, trend(42, after));
    }
    println!("{:?} {:?} {:?}", 1.cmp(&2), "b".cmp("a"), 3.5f64.partial_cmp(&3.5));
    println!("{:?} {}", Ordering::Less.reverse(), 2.cmp(&2) == Ordering::Equal);
    println!("{:?} {:?}", 1.cmp(&1).then(2.cmp(&1)), (1, "z").cmp(&(1, "a")));
    println!("{} {}", 7.max(3), "apple".min("banana"));

    let mut week = Span { start: 30, end: 37 };
    let day = Span::at(33);
    println!("{} {} {}", week.width(), week.covers(&day), day.covers(&week));
    week.stretch(7).stretch(7);
    println!("{}..{}", week.start, week.end);

    println!("{} {}", spread(&[34, 50, 25, 100, 65]), spread(&vec![-3, -1, -7]));
    let path = String::from("home/ada/notes.tar.gz");
    println!("{:?} {:?} {:?}", file_name(&path), file_name("single"), file_name("dir/"));
    println!("{:?} {:?} {:?}", without_extension(file_name(&path)), without_extension(".hidden"), without_extension("plain"));
    println!("{:.1} {:.1}", fahrenheit(100.0), fahrenheit(-40.0));
    println!("{:?}", (0..12).map(nth_fib).collect::<Vec<u64>>());

    let mut scores: Vec<(String, f64)> = vec![
        ("carol".to_string(), 71.5),
        ("alice".to_string(), 93.0),
        ("bob".to_string(), 71.5),
        ("dave".to_string(), 88.25),
    ];
    scores.sort_by(|a, b| b.1.partial_cmp(&a.1).unwrap().then_with(|| a.0.cmp(&b.0)));
    for (rank, (name, score)) in scores.iter().enumerate() {
        println!("{}. {:<6}{:>7.2}", rank + 1, name, score);
    }
    let best = scores.iter().max_by(|a, b| a.1.partial_cmp(&b.1).unwrap()).map(|(n, _)| n.as_str());
    let mean = scores.iter().map(|(_, s)| s).sum::<f64>() / scores.len() as f64;
    println!("{:?} {:.3}", best, mean);

    let text = "the quick brown fox jumps over the lazy dog the end";
    let mut words: Vec<&str> = text.split(' ').collect();
    words.sort();
    words.dedup();
    let mut counts: Vec<(usize, &str)> = words.iter().map(|w| (text.matches(w).count(), *w)).collect();
    counts.sort_by(|a, b| b.cmp(a));
    println!("{:?}", &counts[..3]);
    let longest = words.iter().copied().max_by_key(|w| w.len()).unwrap_or("");
    let initials: String = text.split_whitespace().filter_map(|w| w.chars().next()).collect();
    println!("{} {} {}", longest, initials, initials.to_uppercase());
}
