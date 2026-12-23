// Option, Result, the ? operator.

#[derive(Debug, PartialEq)]
enum ParseError {
    Empty,
    BadDigit(char),
    TooBig,
}

fn parse_digit(c: char) -> Result<u32, ParseError> {
    match c.to_digit(10) {
        Some(d) => Ok(d),
        None => Err(ParseError::BadDigit(c)),
    }
}

fn parse_number(s: &str) -> Result<u32, ParseError> {
    if s.is_empty() {
        return Err(ParseError::Empty);
    }
    let mut n: u32 = 0;
    for c in s.chars() {
        let d = parse_digit(c)?;
        n = n.checked_mul(10).and_then(|n| n.checked_add(d)).ok_or(ParseError::TooBig)?;
    }
    Ok(n)
}

fn add_strings(a: &str, b: &str) -> Result<u32, ParseError> {
    let x = parse_number(a)?;
    let y = parse_number(b)?;
    Ok(x + y)
}

fn first_even(xs: &[i32]) -> Option<i32> {
    for &x in xs {
        if x % 2 == 0 {
            return Some(x);
        }
    }
    None
}

fn half_of_first_even(xs: &[i32]) -> Option<i32> {
    let e = first_even(xs)?;
    Some(e / 2)
}

fn divide(a: f64, b: f64) -> Result<f64, String> {
    if b == 0.0 {
        Err(format!("cannot divide {} by zero", a))
    } else {
        Ok(a / b)
    }
}

struct Account {
    owner: String,
    balance: i64,
}

impl Account {
    fn withdraw(&mut self, amount: i64) -> Result<i64, String> {
        if amount > self.balance {
            return Err(format!("{} has only {}", self.owner, self.balance));
        }
        self.balance -= amount;
        Ok(self.balance)
    }
}

fn main() {
    println!("{:?}", parse_number("1234"));
    println!("{:?}", parse_number(""));
    println!("{:?}", parse_number("12a4"));
    println!("{:?}", parse_number("99999999999"));
    println!("{:?} {:?}", add_strings("40", "2"), add_strings("40", "x"));
    println!("{}", parse_number("7") == Ok(7));

    println!("{:?} {:?}", first_even(&[1, 3, 6, 8]), first_even(&[1, 3]));
    println!("{:?} {:?}", half_of_first_even(&[5, 10]), half_of_first_even(&[]));

    match divide(1.0, 0.0) {
        Ok(v) => println!("ok {}", v),
        Err(e) => println!("error: {}", e),
    }
    if let Ok(v) = divide(9.0, 3.0) {
        println!("nine thirds = {}", v);
    }

    // Option combinators
    let some: Option<i32> = Some(4);
    let none: Option<i32> = None;
    println!("{:?} {:?}", some.map(|x| x * 2), none.map(|x| x * 2));
    println!("{} {}", some.unwrap_or(0), none.unwrap_or(0));
    println!("{} {}", some.is_some(), none.is_none());
    println!("{:?} {:?}", some.and_then(|x| if x > 3 { Some(x) } else { None }), some.filter(|x| *x > 10));
    println!("{:?} {:?}", none.or(Some(9)), some.xor(none));
    println!("{} {}", some.map_or(0, |x| x + 1), none.unwrap_or_else(|| -1));
    println!("{:?} {:?}", some.ok_or("nothing"), none.ok_or("nothing"));
    println!("{}", some.unwrap() + some.expect("has a value"));
    let mut slot = Some(3);
    let taken = slot.take();
    println!("{:?} {:?}", slot, taken);
    if let Some(x) = &mut slot {
        *x += 1;
    }
    let mut maybe = Some(10);
    if let Some(x) = &mut maybe {
        *x += 1;
    }
    if let Some(x) = maybe.as_mut() {
        *x *= 2;
    }
    println!("{:?}", maybe);
    let previous = maybe.replace(0);
    println!("{:?} {:?}", previous, maybe);
    println!("{:?}", maybe.unwrap_or_default());
    let words = vec!["apple", "bob", "cat"];
    let lens: Vec<Option<usize>> = words.iter().map(|w| w.find('b')).collect();
    println!("{:?}", lens);
    let name: Option<&str> = Some("rust");
    println!("{}", name.map(|s| s.len()).unwrap_or(0));
    println!("{:?}", name.zip(Some(1)));

    // Result combinators
    let good: Result<i32, String> = Ok(3);
    let bad: Result<i32, String> = Err("boom".to_string());
    println!("{:?} {:?}", good.clone().map(|x| x + 1), bad.clone().map(|x| x + 1));
    println!("{:?}", bad.clone().map_err(|e| e.len()));
    println!("{} {}", good.is_ok(), bad.is_err());
    println!("{} {}", good.clone().unwrap_or(0), bad.clone().unwrap_or(0));
    println!("{:?} {:?}", good.clone().ok(), bad.clone().err());
    println!("{:?}", good.clone().and_then(|x| if x > 5 { Ok(x) } else { Err("small".to_string()) }));
    println!("{}", bad.clone().unwrap_or_else(|e| e.len() as i32));
    let results: Vec<Result<u32, ParseError>> = vec!["1", "x", "3"].into_iter().map(parse_number).collect();
    println!("{:?}", results);
    let total: u32 = results.iter().filter_map(|r| r.as_ref().ok()).sum();
    println!("{}", total);

    let mut acct = Account { owner: "ada".to_string(), balance: 100 };
    println!("{:?}", acct.withdraw(30));
    println!("{:?}", acct.withdraw(100));
    println!("{}", acct.balance);

    // nested
    let grid: Vec<Vec<Option<i32>>> = vec![vec![Some(1), None], vec![None, Some(4)]];
    let mut sum = 0;
    for row in &grid {
        for cell in row {
            if let Some(v) = cell {
                sum += v;
            }
        }
    }
    println!("{} {:?}", sum, grid[1][1]);
    let pair: (Option<i32>, Result<&str, i32>) = (None, Err(2));
    match pair {
        (Some(_), _) => println!("first"),
        (None, Ok(s)) => println!("second {}", s),
        (None, Err(code)) => println!("code {}", code),
    }
}
