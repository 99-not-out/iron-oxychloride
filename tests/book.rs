// Idioms from the first chapters of any Rust book.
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

fn guess(secret: u32, attempt: u32) -> &'static str {
    match attempt.cmp(&secret) {
        Ordering::Less => "too small",
        Ordering::Greater => "too big",
        Ordering::Equal => "you win",
    }
}

struct Rectangle {
    width: u32,
    height: u32,
}

impl Rectangle {
    fn square(size: u32) -> Self {
        Self { width: size, height: size }
    }
    fn area(&self) -> u32 {
        self.width * self.height
    }
    fn can_hold(&self, other: &Rectangle) -> bool {
        self.width > other.width && self.height > other.height
    }
    fn grow(&mut self, by: u32) -> &mut Self {
        self.width += by;
        self.height += by;
        self
    }
}

fn largest(list: &[i32]) -> i32 {
    let mut largest = list[0];
    for &item in list {
        if item > largest {
            largest = item;
        }
    }
    largest
}

fn first_word(s: &str) -> &str {
    let bytes = s.as_bytes();
    for (i, &item) in bytes.iter().enumerate() {
        if item == b' ' {
            return &s[0..i];
        }
    }
    &s[..]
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
    for attempt in [10, 90, 42] {
        println!("{}: {}", attempt, guess(42, attempt));
    }
    println!("{:?} {:?} {:?}", 1.cmp(&2), "b".cmp("a"), 3.5f64.partial_cmp(&3.5));
    println!("{:?} {}", Ordering::Less.reverse(), 2.cmp(&2) == Ordering::Equal);
    println!("{:?} {:?}", 1.cmp(&1).then(2.cmp(&1)), (1, "z").cmp(&(1, "a")));
    println!("{} {}", 7.max(3), "apple".min("banana"));

    let mut r = Rectangle { width: 30, height: 50 };
    let sq = Rectangle::square(20);
    println!("{} {} {}", r.area(), r.can_hold(&sq), sq.can_hold(&r));
    r.grow(5).grow(5);
    println!("{}x{}", r.width, r.height);

    println!("{} {}", largest(&[34, 50, 25, 100, 65]), largest(&vec![-3, -1, -7]));
    let sentence = String::from("hello brave new world");
    println!("{:?} {:?}", first_word(&sentence), first_word("single"));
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
