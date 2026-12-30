// A function of a trait that is named by the trait's path and kept, not called: it is
// the function of whichever type it is handed afterwards, or of the type that is known
// where it stands.
use std::fmt::Display;

trait Holder {
    type Item;

    fn item(&self) -> &Self::Item;

    fn weight(&self) -> u32 {
        2
    }

    fn shown(&self) -> String
    where
        Self::Item: Display,
    {
        format!("<{}>", self.item())
    }

    fn emptied(self) -> Self
    where
        Self: Sized;

    fn made() -> Self
    where
        Self: Sized;
}

#[derive(Debug)]
struct Has(u8);

impl Holder for Has {
    type Item = u8;

    fn item(&self) -> &u8 {
        &self.0
    }

    fn emptied(self) -> Has {
        Has(0)
    }

    fn made() -> Has {
        Has(1)
    }
}

fn main() {
    // kept in a variable, and what it is called with says whose it is
    let item = Holder::item;
    println!("{}", item(&Has(4)));
    let weight = Holder::weight;
    println!("{}", weight(&Has(4)));
    let shown = Holder::shown;
    println!("{}", shown(&Has(5)));
    let emptied = Holder::emptied;
    println!("{:?}", emptied(Has(6)));

    // handed to something that says what it takes
    let row = vec![Has(1), Has(2)];
    let items: Vec<&u8> = row.iter().map(Holder::item).collect();
    let weights: Vec<u32> = row.iter().map(Holder::weight).collect();
    let texts: Vec<String> = row.iter().map(Holder::shown).collect();
    println!("{:?} {:?} {:?}", items, weights, texts);
    let gone: Vec<Has> = row.into_iter().map(Holder::emptied).collect();
    println!("{:?}", gone);

    // by the type's path, and with the type said
    let by_type = Has::shown;
    let said = <Has as Holder>::item;
    println!("{} {}", by_type(&Has(7)), said(&Has(8)));
    let make: fn() -> Has = Holder::made;
    println!("{:?}", make());
}
