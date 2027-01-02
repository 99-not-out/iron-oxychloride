//! `into_iter` of an iterator is the iterator: of one of the program's own, it
//! is of the same type as before, and has what that has.

struct Countdown {
    left: u32,
    called: &'static str,
}

impl Iterator for Countdown {
    type Item = Result<u32, String>;
    fn next(&mut self) -> Option<Self::Item> {
        self.left = self.left.checked_sub(1)?;
        Some(if self.left == 13 {
            Err(format!("{} will not say 13", self.called))
        } else {
            Ok(self.left)
        })
    }
}

impl Countdown {
    fn from(left: u32) -> Countdown {
        Countdown {
            left,
            called: "the clock",
        }
    }
    fn skip_one(mut self) -> Countdown {
        self.next();
        self
    }
}

struct Launch;

impl IntoIterator for Launch {
    type Item = Result<u32, String>;
    type IntoIter = Countdown;
    fn into_iter(self) -> Countdown {
        Countdown::from(3)
    }
}

/// An enum is changed where it is.
#[derive(Debug)]
enum Tide {
    In(u32),
    Out,
}

impl Iterator for Tide {
    type Item = u32;
    fn next(&mut self) -> Option<u32> {
        match self {
            Tide::In(0) => {
                *self = Tide::Out;
                Some(99)
            }
            Tide::In(n) => {
                *n -= 1;
                Some(*n)
            }
            Tide::Out => None,
        }
    }
}

fn same<I: IntoIterator>(all: I) -> I::IntoIter {
    all.into_iter()
}

fn first<I: Iterator>(all: I) -> Option<I::Item> {
    all.into_iter().next()
}

fn main() {
    println!(
        "{:?}",
        Countdown::from(3)
            .into_iter()
            .collect::<Result<Vec<_>, _>>()
    );
    println!(
        "{:?}",
        Countdown::from(15)
            .into_iter()
            .collect::<Result<Vec<_>, _>>()
    );
    println!(
        "{}",
        Countdown::from(3)
            .into_iter()
            .map(|n| n.unwrap())
            .sum::<u32>()
    );

    let mut count = Countdown::from(5).into_iter();
    count.next();
    println!("{} has {} left", count.called, count.left);
    println!("{}", count.into_iter().skip_one().into_iter().count());
    let launch = Launch.into_iter().into_iter().skip_one();
    println!("{}", launch.left);
    for n in launch.into_iter() {
        println!("{n:?}");
    }

    println!(
        "{:?} {:?}",
        same(Countdown::from(2)).next(),
        first(Countdown::from(1))
    );
    println!("{:?}", IntoIterator::into_iter(Countdown::from(2)).last());

    let mut tide = Tide::In(3);
    println!("{:?}", (&mut tide).into_iter().take(2).collect::<Vec<_>>());
    println!("{:?}", tide.by_ref().into_iter().next());
    println!("{tide:?}");
    let tide = tide.into_iter();
    println!("{tide:?}");
    let mut all = vec![7];
    all.extend(tide.into_iter());
    println!("{all:?}");
}
