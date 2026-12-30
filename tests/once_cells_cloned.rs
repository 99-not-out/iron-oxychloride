// A clone of a cell that is filled once: a cell of its own, with a clone of
// what was there, or with nothing in it. And two of them compared.

use std::cell::OnceCell;
use std::sync::OnceLock;

#[derive(Debug, PartialEq)]
struct Shoal(u8);

impl Clone for Shoal {
    fn clone(&self) -> Shoal {
        Shoal(self.0 + 1)
    }
}

#[derive(Clone, Debug, PartialEq)]
struct Chart {
    name: OnceCell<String>,
    shoals: OnceLock<Vec<Shoal>>,
}

fn main() {
    let empty: OnceCell<u8> = OnceCell::new();
    let copy = empty.clone();
    println!("{:?} {}", copy, copy == empty);
    empty.set(3).unwrap();
    println!("{:?} {:?} {}", empty, copy, copy == empty);
    println!("{}", empty == empty.clone());

    let shoal = Shoal(4);
    let lent = OnceCell::from(&shoal);
    println!("{:?} {:?}", lent.clone(), OnceCell::from(shoal.clone()).clone());

    let chart = Chart { name: OnceCell::from("Lundy".to_string()), shoals: OnceLock::new() };
    let mut other = chart.clone();
    println!("{}", chart == other);
    other.name.get_mut().unwrap().push_str(" (new)");
    chart.shoals.set(vec![Shoal(1)]).unwrap();
    println!("{:?}", chart);
    println!("{:?} {}", other, chart == other);
    println!("{:?}", chart.clone().shoals);
}
