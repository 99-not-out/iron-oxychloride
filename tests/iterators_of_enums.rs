//! `Iterator` for an enum: which variant it is may change as it goes along.

use std::collections::VecDeque;

#[derive(Debug, Clone)]
enum Watch {
    Rising { from: u32, to: u32 },
    Held(u32, usize),
    Over,
}

impl Iterator for Watch {
    type Item = u32;

    fn next(&mut self) -> Option<u32> {
        match self {
            Watch::Rising { from, to } if *from < *to => {
                *from += 1;
                Some(*from - 1)
            }
            Watch::Rising { to, .. } => {
                let to = *to;
                *self = Watch::Held(to, 2);
                self.next()
            }
            Watch::Held(_, 0) => {
                *self = Watch::Over;
                None
            }
            Watch::Held(at, left) => {
                *left -= 1;
                Some(*at)
            }
            Watch::Over => None,
        }
    }
}

/// One of two rows, each of which is an iterator itself.
enum Either<A, B> {
    Left(A),
    Right(B),
}

impl<T, A: Iterator<Item = T>, B: Iterator<Item = T>> Iterator for Either<A, B> {
    type Item = T;

    fn next(&mut self) -> Option<T> {
        match self {
            Either::Left(a) => a.next(),
            Either::Right(b) => b.next(),
        }
    }

    fn size_hint(&self) -> (usize, Option<usize>) {
        match self {
            Either::Left(a) => a.size_hint(),
            Either::Right(b) => b.size_hint(),
        }
    }
}

impl<T, A, B> DoubleEndedIterator for Either<A, B>
where
    A: DoubleEndedIterator<Item = T>,
    B: DoubleEndedIterator<Item = T>,
{
    fn next_back(&mut self) -> Option<T> {
        match self {
            Either::Left(a) => a.next_back(),
            Either::Right(b) => b.next_back(),
        }
    }
}

/// An enum of plain variants: a light that goes round.
#[derive(Clone, Copy, Debug, PartialEq)]
enum Light {
    Red,
    Green,
    Amber,
}

impl Iterator for Light {
    type Item = Light;

    fn next(&mut self) -> Option<Light> {
        let now = *self;
        *self = match now {
            Light::Red => Light::Green,
            Light::Green => Light::Amber,
            Light::Amber => Light::Red,
        };
        Some(now)
    }
}

struct Ship {
    watch: Watch,
    log: Vec<u32>,
}

impl Ship {
    fn keep(&mut self, most: usize) -> usize {
        for hour in &mut self.watch {
            self.log.push(hour);
            if self.log.len() == most {
                break;
            }
        }
        self.log.len()
    }
}

impl Iterator for Ship {
    type Item = String;
    fn next(&mut self) -> Option<String> {
        self.watch.next().map(|hour| format!("h{hour}"))
    }
}

fn total(row: impl Iterator<Item = u32>) -> u32 {
    row.sum()
}

fn sides(left: bool) -> Either<std::ops::Range<u32>, std::vec::IntoIter<u32>> {
    if left {
        Either::Left(0..4)
    } else {
        Either::Right(vec![9, 8, 7].into_iter())
    }
}

fn first_two(row: &mut dyn Iterator<Item = u32>) -> Vec<u32> {
    let mut out = Vec::new();
    while let Some(x) = row.next() {
        out.push(x);
        if out.len() == 2 {
            break;
        }
    }
    out
}

fn main() {
    let watch = Watch::Rising { from: 3, to: 5 };
    println!("{:?}", watch.clone().collect::<Vec<_>>());
    for hour in watch.clone() {
        print!("{hour} ");
    }
    println!("{}", total(watch.clone()));

    // what is gone through by a reference is where it was left
    let mut mine = watch.clone();
    for hour in &mut mine {
        if hour == 5 {
            break;
        }
    }
    println!("{mine:?} {:?} {:?} {mine:?}", mine.next(), mine.next());
    let mut mine = watch.clone();
    println!("{:?}", mine.by_ref().take(3).collect::<Vec<_>>());
    println!("{mine:?}");
    let mut row = Vec::new();
    row.extend(&mut mine);
    println!("{row:?} {mine:?}");

    let mut ship = Ship {
        watch: watch.clone(),
        log: Vec::new(),
    };
    println!("{} {:?} {:?}", ship.keep(3), ship.log, ship.watch);
    println!("{:?}", ship.map(|hour| hour + "!").collect::<VecDeque<_>>());

    println!(
        "{:?} {:?}",
        sides(true).rev().collect::<Vec<_>>(),
        sides(false).size_hint()
    );
    println!(
        "{:?}",
        sides(false)
            .zip(sides(true))
            .map(|(a, b)| a * b)
            .collect::<Vec<_>>()
    );
    let boxed: Vec<Box<dyn Iterator<Item = u32>>> = vec![
        Box::new(watch.clone()),
        Box::new(sides(false)),
        Box::new(0..2),
    ];
    for mut row in boxed {
        println!("{:?} {:?}", row.next(), row.collect::<Vec<_>>());
    }
    let mut mine = watch;
    println!(
        "{:?} {:?} {mine:?}",
        first_two(&mut mine),
        first_two(&mut mine)
    );

    println!("{:?}", Light::Green.take(4).collect::<Vec<_>>());
    let mut light = Light::Red;
    println!(
        "{:?} {light:?}",
        light
            .by_ref()
            .skip(1)
            .step_by(2)
            .take(2)
            .collect::<Vec<_>>()
    );
    println!("{:?} {light:?}", light.nth(1));
    let mut lights = [Light::Red, Light::Amber];
    for light in lights.iter_mut() {
        light.next();
    }
    println!(
        "{lights:?} {:?}",
        lights[0].find(|light| *light == Light::Red)
    );
}
