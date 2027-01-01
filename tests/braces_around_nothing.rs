//! `Cold {}`: braces with nothing between them, after the name of a variant or
//! of a struct that has none of its own. Macros write a value and a pattern so,
//! whichever kind it is of.

#[derive(Debug, Clone, Copy, PartialEq)]
enum Kiln {
    Cold,
    Warming(u32),
    Firing { heat: u32 },
    Bare {},
    Round(),
}

#[derive(Debug, Default, Clone, PartialEq)]
struct Shelf;

#[derive(Debug, Clone, PartialEq)]
struct Empty {}

/// What a macro that knows only the names would write.
macro_rules! names {
    ($kiln:expr; $($variant:ident)*) => {
        match $kiln {
            $(Kiln::$variant { .. } => stringify!($variant),)*
        }
    };
}

fn next(kiln: Kiln) -> Kiln {
    match kiln {
        Kiln::Cold {} => Kiln::Warming { 0: 100 },
        Kiln::Warming { 0: heat } if heat < 300 => Kiln::Warming(heat + 150),
        Kiln::Warming { 0: heat } => Kiln::Firing { heat },
        Kiln::Firing { .. } => Kiln::Bare {},
        Kiln::Bare {} => Kiln::Round {},
        Kiln::Round {} => Kiln::Cold {},
    }
}

fn is_cold(kiln: &Kiln) -> bool {
    matches!(kiln, Kiln::Cold {})
}

fn both(a: Kiln, b: Option<Kiln>) -> &'static str {
    match (a, b) {
        (Kiln::Cold {}, Some(Kiln::Cold {})) => "both cold",
        (Kiln::Cold { .. }, None) => "one, cold",
        (_, Some(Kiln::Cold {} | Kiln::Bare {})) => "the second is out",
        _ => "at work",
    }
}

/// The items of an iterator that only a bound tells, gone through from the end.
struct Stacked<I> {
    of: I,
}

impl<I, T> Iterator for Stacked<I>
where
    I: Iterator<Item = (Shelf, T)>,
{
    type Item = T;

    fn next(&mut self) -> Option<T> {
        self.of.next().map(|(_, pot)| pot)
    }
}

impl<I, T> DoubleEndedIterator for Stacked<I>
where
    I: DoubleEndedIterator<Item = (Shelf, T)>,
{
    fn next_back(&mut self) -> Option<T> {
        self.of.next_back().map(|(_, pot)| pot)
    }
}

fn main() {
    let mut kiln = Kiln::Cold {};
    for _ in 0..7 {
        let name = names!(kiln; Cold Warming Firing Bare Round);
        println!("{kiln:?} is {name}, cold: {}", is_cold(&kiln));
        kiln = next(kiln);
    }
    println!("{}", Kiln::Cold {} == Kiln::Cold);
    println!("{}", both(Kiln::Cold, Some(Kiln::Cold {})));
    println!("{}", both(Kiln::Cold {}, None));
    println!("{}", both(Kiln::Round(), Some(Kiln::Bare {})));
    println!("{}", both(Kiln::Round(), None));

    let shelf = Shelf {};
    let Shelf {} = shelf;
    println!("{:?} {}", shelf, shelf == Shelf::default());
    let Empty {} = Empty {};
    println!("{:?}", Empty {});

    let pots = vec![(Shelf {}, "jug"), (Shelf, "bowl"), (Shelf {}, "cup")];
    let stacked = Stacked {
        of: pots.into_iter(),
    };
    println!("{:?}", stacked.rev().collect::<Vec<_>>());
    let counted = Stacked {
        of: (1..=4).map(|n| (Shelf, n * n)),
    };
    println!(
        "{}",
        counted
            .rev()
            .map(|n| n.to_string())
            .collect::<Vec<_>>()
            .join(" ")
    );
}
