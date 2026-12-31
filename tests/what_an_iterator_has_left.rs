// `as_str` of `Chars`, `as_slice` of a slice's iterator and of a Vec's.
struct Lexer<'a> {
    text: &'a str,
    chars: std::str::Chars<'a>,
}

impl<'a> Lexer<'a> {
    fn new(text: &'a str) -> Self {
        Lexer {
            text,
            chars: text.chars(),
        }
    }

    fn at(&self) -> usize {
        self.text.len() - self.chars.as_str().len()
    }

    fn peek(&self) -> Option<char> {
        self.chars.as_str().chars().next()
    }

    fn word(&mut self) -> &'a str {
        let rest = self.chars.as_str();
        while self.peek().is_some_and(|c| c.is_alphanumeric()) {
            self.chars.next();
        }
        &rest[..rest.len() - self.chars.as_str().len()]
    }
}

struct Args {
    source: std::vec::IntoIter<String>,
}

impl Args {
    fn next_is_option(&self) -> bool {
        self.source
            .as_slice()
            .first()
            .is_some_and(|arg| arg.starts_with('-'))
    }

    fn values(&mut self) -> Vec<String> {
        let mut values = vec![];
        while !self.source.as_slice().is_empty() && !self.next_is_option() {
            values.extend(self.source.next());
        }
        values
    }
}

fn main() {
    let mut lexer = Lexer::new("größe = 3");
    println!("{:?} {}", lexer.word(), lexer.at());
    println!("{:?} {:?}", lexer.chars.next(), lexer.peek());
    println!("{:?}", lexer.chars.as_str());
    println!("{:?} {:?}", lexer.chars.next_back(), lexer.chars.as_str());
    println!(
        "{:?} {:?}",
        lexer.chars.by_ref().count(),
        lexer.chars.as_str()
    );

    let mut args = Args {
        source: ["a", "b", "-v", "c"].map(String::from).to_vec().into_iter(),
    };
    println!("{:?} {:?}", args.values(), args.source.as_slice());
    println!("{} {:?}", args.next_is_option(), args.source.next_back());
    println!("{:?} {}", args.source.as_slice(), args.source.len());

    let numbers = [1, 2, 3, 4, 5];
    let mut left = numbers.iter();
    left.next();
    left.nth_back(0);
    let middle: &[i32] = left.as_slice();
    println!("{middle:?} {}", left.as_slice().iter().sum::<i32>());
    println!("{:?} {:?}", left.next(), left.as_slice());
    let mut owned = vec![(1, 'a'), (2, 'b')].into_iter();
    owned.next();
    println!("{:?}", owned.as_slice());
    println!("{:?}", owned.collect::<Vec<_>>());

    // of a clone, and of what was cloned
    let mut one = "abcd".chars();
    one.next();
    let mut other = one.clone();
    other.next();
    println!("{} {} {:?}", one.as_str(), other.as_str(), one.next());
    println!("{} {}", one.as_str(), other.as_str());
}
