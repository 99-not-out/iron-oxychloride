// `Parse::parse(input)?` by the trait's path: which type it is the function of
// is said by what is done with what it gives, as far on as that may be.

use std::fmt::Debug;

#[derive(Debug, Clone, PartialEq)]
enum Token {
    Number(u32),
    Word(String),
    Comma,
}

struct Input {
    tokens: Vec<Token>,
    at: usize,
}

type Read<T> = Result<T, String>;

trait Parse: Sized {
    fn parse(input: &mut Input) -> Read<Self>;
}

impl Input {
    fn of(text: &str) -> Input {
        let tokens = text
            .split_whitespace()
            .map(|word| match word.parse() {
                _ if word == "," => Token::Comma,
                Ok(n) => Token::Number(n),
                Err(_) => Token::Word(word.to_string()),
            })
            .collect();
        Input { tokens, at: 0 }
    }

    fn next(&mut self) -> Read<Token> {
        let token = self.tokens.get(self.at).cloned();
        self.at += 1;
        token.ok_or_else(|| "nothing more".to_string())
    }

    fn parse<T: Parse>(&mut self) -> Read<T> {
        Parse::parse(self)
    }
}

#[derive(Debug)]
struct Comma;

impl Parse for Comma {
    fn parse(input: &mut Input) -> Read<Comma> {
        match input.next()? {
            Token::Comma => Ok(Comma),
            other => Err(format!("a comma, and not {other:?}")),
        }
    }
}

impl Parse for u32 {
    fn parse(input: &mut Input) -> Read<u32> {
        match input.next()? {
            Token::Number(n) => Ok(n),
            other => Err(format!("a number, and not {other:?}")),
        }
    }
}

impl Parse for String {
    fn parse(input: &mut Input) -> Read<String> {
        match input.next()? {
            Token::Word(word) => Ok(word),
            other => Err(format!("a word, and not {other:?}")),
        }
    }
}

#[derive(Debug)]
struct Pair<A, B> {
    left: A,
    comma: Comma,
    right: B,
}

// The types of `left` and `right` are parameters here, and it is their bounds
// that are asked.
impl<A: Parse, B: Parse> Parse for Pair<A, B> {
    fn parse(input: &mut Input) -> Read<Self> {
        let left = Parse::parse(input)?;
        let comma = input.parse()?;
        let right = Parse::parse(input).map_err(|e| format!("on the right: {e}"))?;
        Ok(Pair { left, comma, right })
    }
}

fn berth(input: &mut Input) -> Read<(String, u32)> {
    let name = Parse::parse(input)?;
    let number = Parse::parse(input)?;
    Ok((name, number))
}

// With a type that goes with each, an argument of the trait's, and functions
// that have parameters of their own.
trait Load: Sized {
    type Error;

    fn load(n: i32) -> Result<Self, Self::Error>;
}

impl Load for u8 {
    type Error = String;

    fn load(n: i32) -> Result<u8, String> {
        u8::try_from(n).map_err(|e| e.to_string())
    }
}

impl Load for bool {
    type Error = i32;

    fn load(n: i32) -> Result<bool, i32> {
        match n {
            0 => Ok(false),
            1 => Ok(true),
            _ => Err(n),
        }
    }
}

trait Made<From>: Sized {
    fn made(from: From) -> Self;
    fn many<I: Into<usize>>(from: From, count: I) -> Vec<Self>;
}

impl Made<char> for String {
    fn made(from: char) -> String {
        format!("the letter {from}")
    }

    fn many<I: Into<usize>>(from: char, count: I) -> Vec<String> {
        vec![from.to_string(); count.into()]
    }
}

impl Made<u8> for String {
    fn made(from: u8) -> String {
        format!("the number {from}")
    }

    fn many<I: Into<usize>>(from: u8, count: I) -> Vec<String> {
        vec![from.to_string(); count.into()]
    }
}

impl Made<u8> for u64 {
    fn made(from: u8) -> u64 {
        from.into()
    }

    fn many<I: Into<usize>>(from: u8, count: I) -> Vec<u64> {
        vec![from as u64; count.into()]
    }
}

fn kept(seen: bool, depth: u8, names: &[String], more: Vec<u64>) -> String {
    format!("{seen} {depth} {names:?} {more:?}")
}

fn shown<T: Debug>(what: Read<T>) {
    println!("{what:?}");
}

fn main() {
    shown::<Pair<u32, String>>(Input::of("12 , quay").parse());
    shown::<Pair<u32, String>>(Input::of("12 quay").parse());
    shown::<Pair<String, Pair<u32, u32>>>(Input::of("a , 1 , 2").parse());
    shown::<Pair<String, Pair<u32, u32>>>(Input::of("a , 1 , b").parse());
    shown(berth(&mut Input::of("north 4")));
    shown(berth(&mut Input::of("north")));

    let depth = Load::load(40).unwrap_or_default();
    let seen = Load::load(1).unwrap();
    let refused = Load::load(300);
    let unseen = Load::load(300);

    let mut names = Vec::new();
    let letter = Made::made('q');
    let number = Made::made(7u8);
    names.push(letter);
    names.push(number);
    names.extend(Made::many('z', 2u8));
    let more = Made::many::<u16>(5, 3);
    println!("{}", kept(seen, depth, &names, more));

    let refused: Result<u8, _> = refused;
    println!("{:?} {:?}", refused, unseen == Ok(true));
    println!("{:?}", unseen.map(|seen: bool| !seen));
}
