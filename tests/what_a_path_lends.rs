//! A trait that `&mut T` has, called by the trait's own name; a parameter that
//! is an `impl Trait` whose methods are generic; and a path that says what
//! `into` and `try_into` make.

use std::fmt::{self, Display};

/// What takes the parts of a label. It is used up: a `&mut Strip` is one, and
/// the strip is there afterwards.
trait Printer: Sized {
    type Done;
    type Jam: fmt::Debug;

    fn word(self, text: &str) -> Result<Self::Done, Self::Jam>;
    fn number(self, n: u64) -> Result<Self::Done, Self::Jam>;

    fn nothing(self) -> Result<Self::Done, Self::Jam> {
        self.word("-")
    }
}

#[derive(Default)]
struct Strip {
    printed: String,
    left: usize,
}

#[derive(Debug, PartialEq)]
struct OutOfInk(usize);

impl<'a> Printer for &'a mut Strip {
    type Done = usize;
    type Jam = OutOfInk;

    fn word(self, text: &str) -> Result<usize, OutOfInk> {
        if text.len() > self.left {
            return Err(OutOfInk(text.len() - self.left));
        }
        self.left -= text.len();
        self.printed.push_str(text);
        self.printed.push('|');
        Ok(self.left)
    }

    fn number(self, n: u64) -> Result<usize, OutOfInk> {
        self.word(&n.to_string())
    }
}

/// Counts what it is given, and prints nothing.
struct Meter;

impl Printer for Meter {
    type Done = usize;
    type Jam = ();

    fn word(self, text: &str) -> Result<usize, ()> {
        Ok(text.len())
    }

    fn number(self, n: u64) -> Result<usize, ()> {
        Ok(n.to_string().len())
    }
}

trait Label {
    fn print<P: Printer>(&self, printer: P) -> Result<P::Done, P::Jam>;
}

impl Label for str {
    fn print<P: Printer>(&self, printer: P) -> Result<P::Done, P::Jam> {
        Printer::word(printer, self)
    }
}

impl Label for u32 {
    fn print<__P>(&self, __printer: __P) -> Result<__P::Done, __P::Jam>
    where
        __P: Printer,
    {
        Printer::number(__printer, *self as u64)
    }
}

impl<T: Label> Label for Option<T> {
    fn print<P: Printer>(&self, printer: P) -> Result<P::Done, P::Jam> {
        match self {
            Some(label) => Label::print(label, printer),
            None => <P as Printer>::nothing(printer),
        }
    }
}

impl<T: Label + ?Sized> Label for &T {
    fn print<P: Printer>(&self, printer: P) -> Result<P::Done, P::Jam> {
        (**self).print(printer)
    }
}

/// The name of a crate that goes by its mark.
#[derive(Clone)]
struct Crate {
    mark: char,
    number: u32,
}

impl From<Crate> for String {
    fn from(c: Crate) -> String {
        format!("{}{:03}", c.mark, c.number)
    }
}

impl TryFrom<Crate> for u8 {
    type Error = String;

    fn try_from(c: Crate) -> Result<u8, String> {
        u8::try_from(c.number).map_err(|e| format!("{}: {e}", c.mark))
    }
}

impl Label for String {
    fn print<P: Printer>(&self, printer: P) -> Result<P::Done, P::Jam> {
        P::word(printer, self)
    }
}

impl Label for Crate {
    fn print<P: Printer>(&self, printer: P) -> Result<P::Done, P::Jam> {
        Label::print(&Into::<String>::into(Clone::clone(self)), printer)
    }
}

struct Press {
    strip: Strip,
    pressed: u32,
}

impl Press {
    /// An `impl Label`, and nothing says how large it is.
    fn press(&mut self, label: &(impl Label + ?Sized)) -> Result<usize, OutOfInk> {
        self.pressed += 1;
        label.print(&mut self.strip)
    }

    fn both(&mut self, one: impl Label, other: &impl Label) -> Result<usize, OutOfInk> {
        self.press(&one)?;
        self.press(other)
    }
}

fn width(label: &impl Label) -> usize {
    label.print(Meter).unwrap()
}

fn shown(x: impl Display) -> String {
    format!("<{x}>")
}

fn main() {
    let mut strip = Strip {
        left: 20,
        ..Strip::default()
    };
    println!("{:?}", Printer::word(&mut strip, "fragile"));
    println!("{:?}", Printer::number(&mut strip, 1200));
    println!("{:?}", Printer::nothing(&mut strip));
    let lent = &mut strip;
    println!("{:?}", Printer::word(&mut *lent, "up"));
    println!("{:?}", Printer::word(lent, "this way"));
    println!("{} {}", strip.printed, strip.left);

    let mut press = Press {
        strip: Strip {
            left: 30,
            ..Strip::default()
        },
        pressed: 0,
    };
    let tea = Crate {
        mark: 'T',
        number: 42,
    };
    println!("{:?}", press.press("glass"));
    println!("{:?}", press.press(&7u32));
    println!("{:?}", press.press(&tea));
    println!("{:?}", press.both(Some(88u32), &None::<Crate>));
    println!("{:?}", press.both(&"ends", &Some(&tea)));
    println!("{:?}", press.both("a good deal too long", &1));
    println!(
        "{} {} {}",
        press.strip.printed, press.strip.left, press.pressed
    );
    println!(
        "{} {} {}",
        width(&tea),
        width(&"four"),
        width(&Some(12345u32))
    );

    println!("{}", shown(Into::<String>::into(tea.clone())));
    println!(
        "{}",
        shown(<Crate as Into<String>>::into(tea.clone()).len())
    );
    println!("{}", Into::<u64>::into(7u8) + 1);
    let narrow = TryInto::<u8>::try_into(tea.clone());
    println!("{narrow:?}");
    let wide = TryInto::<u8>::try_into(Crate {
        mark: 'W',
        number: 300,
    });
    println!("{:?}", wide.map(|n| n + 1));
    let plain = <i32 as TryInto<u8>>::try_into(-1);
    println!("{}", plain.is_err());
    println!(
        "{}",
        std::convert::TryInto::<i8>::try_into(100u64).unwrap_or(i8::MAX)
    );
}
