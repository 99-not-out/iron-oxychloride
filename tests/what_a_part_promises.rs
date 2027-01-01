//! `type Map: Table<Error = Self::Error>`: what a trait says of a type that it
//! has is known of that type wherever it gets to, also within another.

use std::fmt::Debug;

trait Encoder: Sized {
    type Done;
    type Error: Debug;
    type Table: Table<Done = Self::Done, Error = Self::Error>;

    fn word(self, text: &str) -> Result<Self::Done, Self::Error>;
    fn table(self) -> Result<Self::Table, Self::Error>;
}

trait Table {
    type Done;
    type Error: Debug;

    fn entry<V: Encode + ?Sized>(&mut self, key: &str, value: &V) -> Result<(), Self::Error>;
    fn close(self) -> Result<Self::Done, Self::Error>;
}

trait Encode {
    fn encode<E: Encoder>(&self, to: E) -> Result<E::Done, E::Error>;
}

/// Writes the entries of a table into one that is open already.
struct Into<'a, T>(&'a mut T);

impl<'a, T: Table> Encoder for Into<'a, T> {
    type Done = ();
    type Error = T::Error;
    type Table = Into<'a, T>;

    fn word(self, text: &str) -> Result<(), T::Error> {
        self.0.entry(text, &true)
    }

    fn table(self) -> Result<Self, T::Error> {
        Ok(self)
    }
}

impl<T: Table> Table for Into<'_, T> {
    type Done = ();
    type Error = T::Error;

    fn entry<V: Encode + ?Sized>(&mut self, key: &str, value: &V) -> Result<(), T::Error> {
        self.0.entry(key, value)
    }

    fn close(self) -> Result<(), T::Error> {
        Ok(())
    }
}

struct Counted<T> {
    table: T,
    entries: usize,
}

impl<T: Table> Counted<T> {
    fn entry<V: Encode>(&mut self, key: &str, value: V) -> Result<usize, T::Error> {
        self.entries += 1;
        self.table.entry(key, &value)?;
        Ok(self.entries)
    }

    fn close(self) -> Result<T::Done, T::Error> {
        self.table.close()
    }
}

impl Encode for bool {
    fn encode<E: Encoder>(&self, to: E) -> Result<E::Done, E::Error> {
        to.word(if *self { "yes" } else { "no" })
    }
}

impl Encode for str {
    fn encode<E: Encoder>(&self, to: E) -> Result<E::Done, E::Error> {
        to.word(self)
    }
}

impl<T: Encode + ?Sized> Encode for &T {
    fn encode<E: Encoder>(&self, to: E) -> Result<E::Done, E::Error> {
        (**self).encode(to)
    }
}

struct Berth {
    quay: &'static str,
    deep: bool,
}

impl Encode for Berth {
    fn encode<E: Encoder>(&self, to: E) -> Result<E::Done, E::Error> {
        let mut table = to.table()?;
        table.entry("quay", self.quay)?;
        table.entry("deep", &self.deep)?;
        table.close()
    }
}

struct Ship {
    name: &'static str,
    berth: Berth,
}

/// The entries of the berth stand among those of the ship.
impl Encode for Ship {
    fn encode<E: Encoder>(&self, to: E) -> Result<E::Done, E::Error> {
        let mut table = Encoder::table(to)?;
        Table::entry(&mut table, "name", self.name)?;
        Encode::encode(&self.berth, Into(&mut table))?;
        Encode::encode("afloat", Into(&mut table))?;
        let mut counted = Counted { table, entries: 3 };
        if counted.entry("last", true)? > 3 {
            counted.entry("more", "none")?;
        }
        counted.close()
    }
}

#[derive(Default)]
struct Page {
    text: String,
    room: usize,
}

#[derive(Debug)]
struct Full(String);

impl<'a> Encoder for &'a mut Page {
    type Done = usize;
    type Error = Full;
    type Table = &'a mut Page;

    fn word(self, text: &str) -> Result<usize, Full> {
        if self.text.len() + text.len() > self.room {
            return Err(Full(text.to_string()));
        }
        self.text += text;
        Ok(self.text.len())
    }

    fn table(self) -> Result<Self, Full> {
        self.word("{")?;
        Ok(self)
    }
}

impl<'a> Table for &'a mut Page {
    type Done = usize;
    type Error = Full;

    fn entry<V: Encode + ?Sized>(&mut self, key: &str, value: &V) -> Result<(), Full> {
        self.word(key)?;
        self.word("=")?;
        value.encode(&mut **self)?;
        self.word(";").map(drop)
    }

    fn close(self) -> Result<usize, Full> {
        self.word("}")
    }
}

fn main() {
    let ship = Ship {
        name: "Petrel",
        berth: Berth {
            quay: "north",
            deep: true,
        },
    };
    for room in [100, 40, 20] {
        let mut page = Page {
            room,
            ..Page::default()
        };
        println!("{:?}", ship.encode(&mut page));
        println!("{}", page.text);
    }
}
