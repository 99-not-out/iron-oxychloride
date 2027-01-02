// What kept a number from being read, asked for its kind.
use std::num::{IntErrorKind, NonZeroU16, ParseIntError};

fn told(text: &str, e: &ParseIntError) -> String {
    match e.kind() {
        IntErrorKind::Empty => "nothing there".to_string(),
        IntErrorKind::InvalidDigit => format!("{text:?} is no number"),
        IntErrorKind::PosOverflow => format!("{text} is too much"),
        IntErrorKind::NegOverflow => format!("{text} is too little"),
        other => format!("{other:?}"),
    }
}

// as far as it goes: what is too much is the most there can be
fn most(text: &str) -> Result<u8, ParseIntError> {
    text.parse().or_else(|e: ParseIntError| match *e.kind() {
        IntErrorKind::PosOverflow => Ok(u8::MAX),
        _ => Err(e),
    })
}

fn main() {
    for text in ["", "fathoms", "300", "-300", "-", "+", "+7", " 7"] {
        match text.parse::<i8>() {
            Ok(n) => println!("{n}"),
            Err(e) => println!("{} ({e})", told(text, &e)),
        }
    }
    println!("{:?} {:?} {:?}", most("12"), most("1200"), most("-1"));
    let nought = "0".parse::<NonZeroU16>().unwrap_err();
    println!("{} {:?}", told("0", &nought), nought);
    let kind = u32::from_str_radix("12z", 10).unwrap_err().kind().clone();
    println!(
        "{kind:?} {} {}",
        kind == IntErrorKind::InvalidDigit,
        kind == IntErrorKind::Zero
    );
    println!("{:?}", "".parse::<u64>().map_err(|e| e.kind().to_owned()));
}
