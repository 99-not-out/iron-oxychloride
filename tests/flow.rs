// Control flow and patterns.
#[derive(Debug, Clone, Copy, PartialEq)]
enum Suit { Hearts, Spades }

#[derive(Debug, Clone, Copy, PartialEq)]
enum Card {
    Number(u8, Suit),
    Face(char, Suit),
    Joker,
}

#[derive(Debug, Clone, PartialEq)]
struct Config {
    name: String,
    retries: u32,
    verbose: bool,
    ratio: f64,
}

fn score(card: Card) -> u32 {
    match card {
        Card::Number(n @ 2..=10, _) => n as u32,
        Card::Number(1, Suit::Spades) => 50,
        Card::Number(..) => 0,
        Card::Face('K' | 'Q' | 'J', suit) if suit == Suit::Hearts => 20,
        Card::Face(_, _) => 10,
        Card::Joker => 100,
    }
}

fn classify(n: i32) -> &'static str {
    match n {
        i32::MIN..=-1 => "negative",
        0 => "zero",
        x if x % 2 == 0 => "even",
        1 | 3 | 5 | 7 | 9 => "small odd",
        _ => "odd",
    }
}

fn describe(pair: (i32, i32)) -> String {
    match pair {
        (0, 0) => "origin".to_string(),
        (x, 0) | (0, x) => format!("on an axis at {}", x),
        (x, y) if x == y => format!("diagonal {}", x),
        (x, y) => format!("({}, {})", x, y),
    }
}

fn first_and_last(xs: &[i32]) -> Option<(i32, i32)> {
    match xs {
        [] => None,
        [only] => Some((*only, *only)),
        [first, .., last] => Some((*first, *last)),
    }
}

fn find_pair(xs: &[i32], target: i32) -> Option<(usize, usize)> {
    'outer: for i in 0..xs.len() {
        for j in i + 1..xs.len() {
            if xs[i] + xs[j] == target {
                return Some((i, j));
            }
            if xs[i] + xs[j] > target * 10 {
                continue 'outer;
            }
        }
    }
    None
}

fn parse_kv(line: &str) -> Option<(&str, i32)> {
    let (key, value) = line.split_once('=')?;
    let value = value.trim().parse::<i32>().ok()?;
    Some((key.trim(), value))
}

fn collatz_max(start: u64) -> (u64, u32) {
    let mut n = start;
    let mut peak = n;
    let mut steps = 0;
    loop {
        if n == 1 {
            break (peak, steps);
        }
        n = if n % 2 == 0 { n / 2 } else { 3 * n + 1 };
        if n > peak {
            peak = n;
        }
        steps += 1;
    }
}

fn main() {
    let cards = [Card::Number(7, Suit::Hearts), Card::Number(1, Suit::Spades), Card::Number(1, Suit::Hearts),
                 Card::Face('K', Suit::Hearts), Card::Face('K', Suit::Spades), Card::Joker];
    let scores: Vec<u32> = cards.iter().map(|c| score(*c)).collect();
    println!("{:?} total {}", scores, scores.iter().sum::<u32>());
    for n in [-5, 0, 4, 7, 11] {
        print!("{} ", classify(n));
    }
    println!();
    for pair in [(0, 0), (3, 0), (0, -2), (4, 4), (1, 2)] {
        println!("{}", describe(pair));
    }
    println!("{:?} {:?} {:?}", first_and_last(&[]), first_and_last(&[7]), first_and_last(&[1, 2, 3]));
    println!("{:?} {:?}", find_pair(&[1, 4, 6, 9], 13), find_pair(&[1, 2], 99));
    println!("{:?} {:?} {:?}", parse_kv("width = 80"), parse_kv("oops"), parse_kv("x=abc"));
    println!("{:?}", collatz_max(27));

    let base = Config { name: "base".to_string(), retries: 3, verbose: false, ratio: 0.5 };
    let loud = Config { verbose: true, name: String::from("loud"), ..base.clone() };
    println!("{:?}\n{:?} {}", base, loud, base == loud);
    let Config { name, retries, .. } = &loud;
    println!("{} {}", name, retries);

    let value = Some(3);
    if let Some(n) = value {
        println!("got {}", n);
    } else {
        println!("nothing");
    }
    let Some(doubled) = value.map(|n| n * 2) else {
        panic!("unreachable");
    };
    println!("{}", doubled);

    let mut stack = vec![1, 2, 3];
    while let Some(top) = stack.pop() {
        if top == 2 {
            stack.push(10);
            stack.push(20);
            continue;
        }
        print!("{} ", top);
    }
    println!();

    let label = 'search: {
        for n in 1..100 {
            if n * n > 500 {
                break 'search n;
            }
        }
        0
    };
    println!("{}", label);

    let x = 5;
    let x = x * 2;
    {
        let x = "shadowed";
        println!("{}", x);
    }
    println!("{}", x);

    let t = (1, ("two", 3.0), [4, 5]);
    let (a, (b, c), [d, e]) = t;
    println!("{} {} {} {} {} {}", a, b, c, d, e, (t.1).0);
    let nested = Some(Some(3));
    if let Some(Some(n)) = nested {
        println!("{}", n);
    }
    let r: Result<u8, String> = Err("bad".to_string());
    match &r {
        Ok(v) if *v > 10 => println!("big {}", v),
        Ok(v) => println!("small {}", v),
        Err(e) => println!("error: {} ({} bytes)", e, e.len()),
    }
    let grid = [[1, 2, 3], [4, 5, 6]];
    let mut total = 0;
    for row in grid.iter() {
        for &cell in row {
            if cell % 2 == 0 { continue; }
            total += cell;
        }
    }
    println!("{} {}", total, matches!(cards[5], Card::Joker));
}
