//! `Self::Value::MAX`, `<S as Hold>::Row::new()`: what belongs to a type that is
//! named through a trait; and methods of a trait whose type parameter has the
//! name of the caller's.

use std::fmt::Debug;

trait Dial {
    type Value: Debug;
    type Error: Debug;

    fn turned(&self, to: i128) -> Result<Self::Value, Self::Error>;
}

/// A dial for each kind of number.
macro_rules! dials {
    ($($name:ident: $ty:ident)*) => {
        $(
            struct $name;

            impl Dial for $name {
                type Value = $ty;
                type Error = String;

                fn turned(&self, to: i128) -> Result<Self::Value, Self::Error> {
                    if to >= Self::Value::MIN as i128 && to <= Self::Value::MAX as i128 {
                        Ok(to as Self::Value)
                    } else {
                        Err(format!("{to} is not in {}..={}", Self::Value::MIN, <Self as Dial>::Value::MAX))
                    }
                }
            }
        )*
    };
}

dials! { Small: i8 Wide: u32 }

struct Fine;

impl Dial for Fine {
    type Value = f64;
    type Error = ();

    fn turned(&self, to: i128) -> Result<f64, ()> {
        let to = to as Self::Value;
        if to.abs() < Self::Value::INFINITY {
            Ok(Self::Value::max(to, 0.5) / 4.0)
        } else {
            Err(())
        }
    }
}

/// A store, and what it keeps its rows in.
trait Hold {
    type Row: Debug;
    type Dial: Dial;
    const ROWS: usize;
}

#[derive(Debug)]
struct Shed;

impl Hold for Shed {
    type Row = Vec<u8>;
    type Dial = Wide;
    const ROWS: usize = 3;
}

struct Yard<H>(H);

impl<H: Hold> Yard<H> {
    const ALL: usize = <H as Hold>::ROWS * 2;
}

/// Takes what it is asked for out of a line of text.
trait Seed<'a>: Sized {
    type Value;
    fn grow(self, from: &'a str) -> Self::Value;
}

trait Viewer<'a>: Sized {
    type Value;
    fn view(self, part: &'a str) -> Self::Value;
}

trait Bed<'a> {
    type Error;
    fn next<V>(&mut self, seed: V) -> Result<V::Value, Self::Error>
    where
        V: Seed<'a>;
}

struct Row<'a> {
    left: std::str::Split<'a, char>,
}

impl<'a> Bed<'a> for Row<'a> {
    type Error = &'static str;

    fn next<V>(&mut self, seed: V) -> Result<V::Value, Self::Error>
    where
        V: Seed<'a>,
    {
        self.left
            .next()
            .map(|part| seed.grow(part))
            .ok_or("the row is at its end")
    }
}

struct Part<V> {
    skip: usize,
    viewer: V,
}

impl<'a, V> Seed<'a> for Part<V>
where
    V: Viewer<'a>,
{
    type Value = V::Value;

    fn grow(self, from: &'a str) -> Self::Value {
        self.viewer.view(&from[self.skip..])
    }
}

struct Gardener<B> {
    bed: B,
}

impl<B> Gardener<B> {
    /// The `V` of this is a viewer, and the `V` of `next` is a seed.
    fn tend<'a, V>(&mut self, skip: usize, viewer: V) -> Result<V::Value, B::Error>
    where
        B: Bed<'a>,
        V: Viewer<'a>,
    {
        self.bed.next(Part { skip, viewer })
    }
}

struct Length;

impl<'a> Viewer<'a> for Length {
    type Value = usize;

    fn view(self, part: &'a str) -> usize {
        part.len()
    }
}

struct Lent;

impl<'a> Viewer<'a> for Lent {
    type Value = &'a str;

    fn view(self, part: &'a str) -> &'a str {
        part
    }
}

fn main() {
    println!("{:?} {:?}", Small.turned(-128), Small.turned(128));
    println!("{:?} {:?}", Wide.turned(4_000_000_000), Wide.turned(-1));
    println!("{:?} {:?}", Fine.turned(6), Fine.turned(-6));

    let mut row = <Shed as Hold>::Row::with_capacity(4);
    row.push(7);
    println!(
        "{:?} {:?} {:?}",
        row,
        <Shed as Hold>::Row::new(),
        <Shed as Hold>::Row::from([1u8, 2])
    );
    println!(
        "{} {}",
        <<Shed as Hold>::Dial as Dial>::Value::BITS,
        Yard::<Shed>::ALL
    );
    println!("{:?}", <Shed as Hold>::Dial::turned(&Wide, 9));
    let yard = Yard(Shed);
    println!("{:?}", yard.0);

    let mut gardener = Gardener {
        bed: Row {
            left: "beans,peas,leeks".split(','),
        },
    };
    println!("{:?}", gardener.tend(0, Length));
    println!("{:?}", gardener.tend(1, Lent));
    println!("{:?}", gardener.tend(2, Lent));
    println!("{:?}", gardener.tend(0, Length));
}
