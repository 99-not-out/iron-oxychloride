// `ToOwned` as a supertrait: a method of the trait can give back
// `Self::Owned`, which is a `String` for a `str`, a `Vec` for a slice, and
// the type itself for whatever is `Clone`.
use std::borrow::ToOwned;

trait Abridged: ToOwned {
    /// The first three of whatever this is made of.
    fn abridged(&self) -> Self::Owned;
}

impl Abridged for str {
    fn abridged(&self) -> Self::Owned {
        self.chars().take(3).collect()
    }
}

impl Abridged for [u16] {
    fn abridged(&self) -> Self::Owned {
        self.iter().take(3).copied().collect()
    }
}

#[derive(Clone, Debug)]
struct Pennant {
    hoists: u8,
    colours: Vec<&'static str>,
}

impl Abridged for Pennant {
    fn abridged(&self) -> Self::Owned {
        Pennant { hoists: self.hoists.min(3), colours: self.colours.iter().take(3).copied().collect() }
    }
}

/// Anything that can be abridged, abridged twice over.
fn twice<T: Abridged + ?Sized>(what: &T) -> (T::Owned, T::Owned) {
    (what.abridged(), what.abridged())
}

/// `ToOwned` as a bound of its own.
fn kept<T: ToOwned + ?Sized>(what: &T) -> T::Owned {
    what.to_owned()
}

fn main() {
    let name: String = "Halcyon".abridged();
    println!("{name}");

    let soundings = [14u16, 12, 9, 7, 6];
    let first: Vec<u16> = soundings[..].abridged();
    println!("{first:?}");

    let flown = Pennant { hoists: 5, colours: vec!["red", "white", "blue", "yellow"] };
    let short = flown.abridged();
    println!("{short:?} from {} colours", flown.colours.len());

    let (port, again) = twice("starboard");
    println!("{port} {again} {}", port.len() + again.len());
    let (a, b) = twice(&soundings[1..]);
    println!("{a:?} {b:?}");
    let (c, _) = twice(&flown);
    println!("{}", c.hoists);

    let copied: Vec<u16> = kept(&soundings[3..]);
    let lee: String = kept("lee");
    let seven: u32 = kept(&7u32);
    println!("{copied:?} {lee} {seven}");
    let mut longer = kept(&lee[..]);
    longer.push_str("ward");
    println!("{longer} {}", lee.len());
}
