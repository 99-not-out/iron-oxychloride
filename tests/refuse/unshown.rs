// What is written out has to implement the trait that writes it: Debug for
// `{:?}`, Display for `{}`. A type of the library's is asked the same as a
// type of the program's, and so is what is inside one.

use std::fmt;
use std::fmt::Write;

struct Gasket {
    bore: u32,
}

struct Flange {
    bolts: u8,
}

impl fmt::Display for Flange {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        write!(f, "flange of {} bolts", self.bolts)
    }
}

#[derive(Debug)]
struct Valve {
    turns: u8,
}

fn main() {
    let gasket = Gasket { bore: 40 };
    let flange = Flange { bolts: 8 };
    let valve = Valve { turns: 3 };

    println!("{:?}", gasket);
    println!("{}", gasket);
    println!("{:?}", flange);
    println!("{}", valve);
    println!("{:#?}", gasket);
    println!("{gasket:?}");

    // what is inside
    let spares = vec![Gasket { bore: 10 }, Gasket { bore: 12 }];
    println!("{:?}", spares);
    let maybe = Some(Gasket { bore: 14 });
    println!("{:?}", maybe);
    let pair = (1u8, Gasket { bore: 16 });
    println!("{:?}", pair);
    println!("{:?}", &gasket);
    let boxed = Box::new(Gasket { bore: 18 });
    println!("{}", boxed);

    // the library's own
    let sizes = vec![1, 2, 3];
    println!("{}", sizes);
    println!("{}", Some(5));
    println!("{}", (1, 2));
    println!("{}", ());

    // the other macros that write
    let text = format!("{} and {:?}", gasket, flange);
    eprintln!("{:?}", gasket);
    print!("{}", gasket);
    let mut out = String::new();
    write!(out, "{}", gasket).unwrap();
    writeln!(out, "{:?}", gasket).unwrap();
    println!("{} {} {}", text, out, gasket.bore + flange.bolts as u32 + valve.turns as u32);
}
