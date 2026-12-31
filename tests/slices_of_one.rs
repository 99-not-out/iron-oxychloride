// `std::slice::from_ref`: one value, seen as a slice of it.
use std::slice;

#[derive(Debug, Clone, PartialEq)]
enum Digits {
    One(u64),
    Many(Vec<u64>),
}

impl Digits {
    fn all(&self) -> &[u64] {
        match self {
            Digits::One(digit) => slice::from_ref(digit),
            Digits::Many(digits) => digits,
        }
    }

    fn sum(&self) -> u64 {
        self.all().iter().sum()
    }
}

struct Crate {
    label: String,
}

fn labels(crates: &[Crate]) -> String {
    crates
        .iter()
        .map(|c| c.label.as_str())
        .collect::<Vec<_>>()
        .join(",")
}

fn main() {
    let (one, many) = (Digits::One(7), Digits::Many(vec![1, 2, 3]));
    println!("{:?} {:?}", one.all(), many.all());
    println!("{} {} {}", one.sum(), many.sum(), one.all().len());
    println!("{}", one.all() == [7]);
    let figs = Crate {
        label: "figs".into(),
    };
    println!("{}", labels(slice::from_ref(&figs)));
    println!(
        "{}",
        labels(&[
            figs,
            Crate {
                label: "dates".into()
            }
        ])
    );
    println!("{:?}", std::slice::from_ref(&"text").concat());
    println!("{:?}", slice::from_ref(&'x').first());
    println!(
        "{:?}",
        slice::from_ref(&0.5)
            .iter()
            .chain(&[1.5])
            .collect::<Vec<_>>()
    );
}
