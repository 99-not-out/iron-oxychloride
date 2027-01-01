// A `&` before an `if`, a `match` or a block, where a `&str` or a `&[T]` is
// wanted: each branch gives a String or a Vec, and what is lent is that.

use std::fmt::Debug;

#[derive(Debug, Clone, PartialEq)]
enum Mark {
    Buoy(u8),
    Named(String),
}

enum Chart<'a> {
    Blank { secret: bool },
    Single,
    Rows(&'a [u8]),
    Names(&'a [&'a str]),
}

fn marks(chart: &Chart) -> usize {
    let marks: &[_] = &match chart {
        Chart::Blank { secret } => {
            if *secret {
                unreachable!()
            } else {
                vec![]
            }
        }
        Chart::Single => vec![Mark::Buoy(1)],
        Chart::Rows(rows) => rows.iter().map(|n| Mark::Buoy(*n)).collect(),
        Chart::Names(names) => names.iter().map(|n| Mark::Named(n.to_string())).collect(),
    };
    println!("{marks:?}");
    marks.len()
}

fn shout(text: &str) -> usize {
    println!("{text}!");
    text.len()
}

fn field(depth: usize) -> String {
    format!("field{depth}")
}

fn other(depth: usize) -> String {
    format!("other{depth}")
}

fn main() {
    println!("{}", marks(&Chart::Blank { secret: false }));
    println!("{}", marks(&Chart::Single));
    println!("{}", marks(&Chart::Rows(&[3, 5])));
    println!("{}", marks(&Chart::Names(&["Wick", "Leith"])));

    let depth = 12;
    let text: &str = &if depth > 10 {
        format!("{depth} fathoms")
    } else {
        String::from("shallow")
    };
    println!("{text}");
    shout(&match depth {
        12 => "twelve".to_string(),
        _ => String::new(),
    });
    shout(&{
        let mut word = String::from("deep");
        word.push('!');
        word
    });

    // an array as a slice, a row that is changed, and an object
    let tides: &[i32] = &if depth > 10 { [4, 1, 3] } else { [0; 3] };
    let sorted: &mut [i32] = &mut if depth > 10 { tides.to_vec() } else { vec![] };
    sorted.sort();
    println!("{tides:?} {sorted:?}");
    let shown: &dyn Debug = &if depth > 10 { Some(depth) } else { None };
    println!("{shown:?}");

    // what a function is cast to may leave open what the function says
    let names: Vec<String> = (0..tides.len()).map(field as fn(_) -> _).collect();
    println!("{names:?}");
    let named = if depth > 10 {
        other as fn(_) -> _
    } else {
        field
    };
    println!("{}", named(7));
}
