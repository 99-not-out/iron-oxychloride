// The standard iterator adaptors have types that can be written out, where
// `impl Iterator<Item = ..>` would do as well. A struct field needs the written one.
use std::iter::{Chain, Cycle, Enumerate, Peekable, Rev, Skip, StepBy, Take, Zip};
use std::slice::Iter;
use std::str::Chars;
use std::vec::IntoIter;

// the watch list starts over when it runs out
fn rota(crew: Vec<&'static str>) -> Take<Cycle<IntoIter<&'static str>>> {
    crew.into_iter().cycle().take(5)
}

fn end_to_end<'a>(low: &'a [u8], high: &'a [u8]) -> Chain<Iter<'a, u8>, Iter<'a, u8>> {
    low.iter().chain(high.iter())
}

fn countdown(from: Vec<u8>) -> Rev<IntoIter<u8>> {
    from.into_iter().rev()
}

fn every_other(xs: &[i32]) -> StepBy<Iter<'_, i32>> {
    xs.iter().step_by(2)
}

fn numbered(text: &str) -> Enumerate<Chars<'_>> {
    text.chars().enumerate()
}

fn middle(xs: Vec<i64>) -> Take<Skip<IntoIter<i64>>> {
    xs.into_iter().skip(1).take(2)
}

fn paired(a: Vec<char>, b: Vec<u8>) -> Zip<IntoIter<char>, IntoIter<u8>> {
    a.into_iter().zip(b)
}

// the paths spelled out, as they are without a `use`
fn spelled(xs: Vec<u8>) -> std::iter::Rev<std::vec::IntoIter<u8>> {
    xs.into_iter().rev()
}

struct Words<'a> {
    rest: Peekable<Chars<'a>>,
}

impl<'a> Words<'a> {
    fn new(text: &'a str) -> Words<'a> {
        Words { rest: text.chars().peekable() }
    }

    fn word(&mut self) -> Option<String> {
        while self.rest.peek() == Some(&' ') {
            self.rest.next();
        }
        let mut word = String::new();
        while let Some(c) = self.rest.peek() {
            if *c == ' ' {
                break;
            }
            word.push(*c);
            self.rest.next();
        }
        if word.is_empty() { None } else { Some(word) }
    }
}

fn main() {
    let watch: Vec<&str> = rota(vec!["Ane", "Bo", "Cy"]).collect();
    println!("{:?}", watch);
    println!("{:?}", end_to_end(&[1, 2], &[9]).collect::<Vec<_>>());
    println!("{:?}", countdown(vec![1, 2, 3]).collect::<Vec<_>>());
    println!("{:?}", every_other(&[10, 20, 30, 40, 50]).collect::<Vec<_>>());
    for (i, c) in numbered("ab") {
        print!("{}{} ", i, c);
    }
    println!();
    println!("{}", middle(vec![5, 6, 7, 8]).sum::<i64>());
    println!("{:?}", paired(vec!['x', 'y'], vec![1, 2, 3]).collect::<Vec<_>>());
    println!("{:?}", spelled(vec![4, 5]).next());

    let mut words = Words::new("  haul   away ");
    println!("{:?} {:?} {:?}", words.word(), words.word(), words.word());

    // as the type of a variable
    let letters: Chars = "hey".chars();
    let back: Rev<Chars> = letters.rev();
    println!("{}", back.collect::<String>());
}
