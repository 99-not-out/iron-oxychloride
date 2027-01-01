// What a function returns may have an `impl Trait` for a part of it.

use std::fmt::{Debug, Display};

trait Tokens {
    fn tokens(&self) -> String;
}

impl Tokens for u8 {
    fn tokens(&self) -> String {
        format!("u8 {self}")
    }
}

impl<T: Tokens> Tokens for Option<T> {
    fn tokens(&self) -> String {
        self.as_ref().map_or("none".to_string(), |one| one.tokens())
    }
}

fn labelled(n: i32) -> (u8, impl Display) {
    (1, n)
}

fn both() -> (impl Display, impl Debug + Clone) {
    ("ash", vec![1, 2])
}

fn beside<'a, T: Display + Clone>(one: &'a T, more: &str) -> Result<(&'a T, impl Display), String> {
    if more.is_empty() {
        return Err("no more".to_string());
    }
    Ok((one, format!("{one}{more}")))
}

fn split(found: bool) -> Option<(usize, impl Tokens)> {
    let tokens: Option<u8> = if found { Some(7) } else { None };
    Some((usize::from(found), tokens))
}

struct Hold(i32);

impl Hold {
    fn twice(&self) -> Option<(&i32, impl Display + '_)> {
        Some((&self.0, &self.0))
    }
}

fn main() {
    let (number, shown) = labelled(3);
    println!("{number} {shown}");
    let (name, row) = both();
    println!("{name} {:?}", row.clone());
    let (one, more) = beside(&5, "!").unwrap();
    println!("{one} {more}");
    println!("{:?}", beside(&"oak", "").map(|(one, _)| one));
    for found in [true, false] {
        let (count, tokens) = split(found).unwrap();
        println!("{count} {}", tokens.tokens());
    }
    let hold = Hold(4);
    let (one, again) = hold.twice().unwrap();
    println!("{one} {again}");
}
