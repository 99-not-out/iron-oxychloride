// What a closure's `?` passes on is made into the error that the closure
// returns, which only what comes after the `?` may say.
use std::fmt::Debug;

#[derive(Debug, PartialEq)]
enum Stop<T, E> {
    Early(T),
    Failed(E),
}

impl<T, E> From<E> for Stop<T, E> {
    fn from(e: E) -> Self {
        Stop::Failed(e)
    }
}

#[derive(Debug)]
struct Torn(u8);

#[derive(Debug)]
struct Spoiled(String);

impl From<Torn> for Spoiled {
    fn from(torn: Torn) -> Spoiled {
        Spoiled(format!("torn at {}", torn.0))
    }
}

fn page(n: u8) -> Result<u8, Torn> {
    if n % 5 == 0 {
        Err(Torn(n))
    } else {
        Ok(n * 2)
    }
}

trait Pages {
    type Item;
    type Error;

    fn turn(&mut self) -> Result<Option<Self::Item>, Self::Error>;

    fn each<E, F>(&mut self, mut f: F) -> Result<(), E>
    where
        E: From<Self::Error>,
        F: FnMut(Self::Item) -> Result<(), E>,
    {
        while let Some(item) = self.turn()? {
            f(item)?;
        }
        Ok(())
    }

    fn all<F>(&mut self, mut f: F) -> Result<bool, Self::Error>
    where
        F: FnMut(Self::Item) -> Result<bool, Self::Error>,
    {
        let gone = self.each(|item| {
            if !f(item)? {
                return Err(Stop::Early(false));
            }
            Ok(())
        });
        match gone {
            Ok(()) => Ok(true),
            Err(Stop::Early(held)) => Ok(held),
            Err(Stop::Failed(e)) => Err(e),
        }
    }
}

struct Book {
    at: u8,
    end: u8,
}

impl Pages for Book {
    type Item = u8;
    type Error = Torn;

    fn turn(&mut self) -> Result<Option<u8>, Torn> {
        if self.at == self.end {
            return Ok(None);
        }
        self.at += 1;
        page(self.at).map(Some)
    }
}

fn stop(e: impl Debug) -> ! {
    panic!("stopped by {e:?}")
}

fn main() {
    // said by a `return` after it
    let read = |n: u8| {
        let m = page(n)?;
        if m == 4 {
            return Err(Spoiled("four".to_string()));
        }
        Ok(m)
    };
    println!("{:?} {:?} {:?}", read(5), read(2), read(3));

    // said by what the closure is given to
    let all: Result<Vec<u8>, Spoiled> = (1..4).map(|n| Ok(page(n)? + 1)).collect();
    println!("{all:?}");

    println!("{:?}", Book { at: 0, end: 4 }.all(|n| Ok(n < 9)));
    println!("{:?}", Book { at: 0, end: 4 }.all(|n| Ok(n < 3)));
    println!("{:?}", Book { at: 2, end: 7 }.all(|n| Ok(n < 99)));
    println!("{:?}", Book { at: 5, end: 9 }.all(|n| Ok(page(n)? != 28)));

    // one that never returns gives a `!`, and there is no such error
    let Ok(two) = page(1).map_err(|torn| panic!("{torn:?}"));
    let Ok(four) = page(2).map_err(stop);
    println!("{two} {four}");
}
