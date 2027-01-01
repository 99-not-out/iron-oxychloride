// Two dozen kinds of a tree that hold one another, as those of a syntax tree
// do: there are more ways among them than can be gone one by one.

use std::fmt::Debug;

/// Things, and what stands between them.
#[derive(Debug, Clone, Default)]
pub struct Strung<T, B> {
    inner: Vec<(T, B)>,
    last: Option<Box<T>>,
}

impl<T, B: Default> Strung<T, B> {
    fn of(things: Vec<T>) -> Self {
        let mut all = Strung {
            inner: Vec::new(),
            last: None,
        };
        for thing in things {
            if let Some(before) = all.last.take() {
                all.inner.push((*before, B::default()));
            }
            all.last = Some(Box::new(thing));
        }
        all
    }

    fn iter(&self) -> impl Iterator<Item = &T> {
        self.inner
            .iter()
            .map(|(thing, _)| thing)
            .chain(self.last.as_deref())
    }
}

#[derive(Debug, Clone, Default)]
pub struct Comma;

// each kind holds all the others, and a row of them
macro_rules! kinds {
    ($($name:ident)*) => { kinds! { @each [$($name)*] $($name)* } };
    (@each $all:tt $($name:ident)*) => { $( kinds! { @one $name $all } )* };
    (@one $name:ident [$($other:ident)*]) => {
        #[derive(Debug, Clone)]
        #[allow(dead_code)]
        pub enum $name {
            Nothing,
            $( $other(Strung<$other, Comma>), )*
        }

        impl $name {
            fn depth(&self) -> usize {
                match self {
                    $name::Nothing => 0,
                    $( $name::$other(all) => 1 + all.iter().map(|it| it.depth()).max().unwrap_or(0), )*
                }
            }
        }
    };
}

kinds! { Hull Keel Mast Boom Sail Rope Deck Helm Spar Reef Knot Oar Bow Stern Port Star Hold Cabin Galley Bilge Cleat Stay Shroud Jib }

// the same of a tree that borrows the text it was read from: one of the kinds
// has the words, and every other leads back to it
macro_rules! borrowed {
    ($($name:ident)*) => { borrowed! { @each [$($name)*] $($name)* } };
    (@each $all:tt $($name:ident)*) => { $( borrowed! { @one $name $all } )* };
    (@one $name:ident [$($other:ident)*]) => {
        #[derive(Debug, Clone)]
        #[allow(dead_code)]
        pub enum $name<'a> {
            Word(Box<Word<'a>>),
            $( $other(Box<$other<'a>>), )*
        }
    };
}

#[derive(Debug, Clone)]
#[allow(dead_code)]
pub enum Word<'a> {
    Plain(&'a str),
    Chain(Box<Chain<'a>>),
    Line(Box<Line<'a>>),
}

borrowed! { Chain Line Buoy Float Hook Ring Link Pin Shackle Swivel Anchor Winch Drum Pawl Brake Crank }

fn first<'a>(text: &'a str) -> Word<'a> {
    Word::Plain(text.split(' ').next().unwrap_or(""))
}

fn chained(word: Word<'_>) -> Chain<'_> {
    let held = Box::new(word);
    Chain::Line(Box::new(Line::Word(held)))
}

fn plain<'a>(chain: &Chain<'a>) -> Option<&'a str> {
    match chain {
        Chain::Word(word) => match &**word {
            Word::Plain(text) => Some(text),
            Word::Chain(inner) => plain(inner),
            Word::Line(_) => None,
        },
        Chain::Line(line) => match &**line {
            Line::Word(word) => plain(&Chain::Word(word.clone())),
            _ => None,
        },
        _ => None,
    }
}

fn told(what: &impl Debug) -> usize {
    format!("{what:?}").len()
}

fn main() {
    let sails = Strung::of(vec![
        Sail::Nothing,
        Sail::Rope(Strung::of(vec![Rope::Nothing])),
    ]);
    let mast = Mast::Sail(sails.clone());
    let hull = Hull::Mast(Strung::of(vec![mast.clone(), Mast::Nothing, mast]));
    println!("{} {} {}", hull.depth(), sails.iter().count(), told(&hull));

    let word;
    {
        let text = String::from("splice the rope");
        let chain = chained(first(&text));
        word = plain(&chain).map(str::to_string);
        println!("{chain:?}");
    }
    println!("{word:?}");
}
