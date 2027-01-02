// The variants of an enum may be numbered where some of them have fields, if
// it is said what the numbers are of: and it is by those that they are told
// apart, and come before one another.

use std::collections::BTreeSet;
use std::hash::{DefaultHasher, Hash, Hasher};
use std::mem::discriminant;

const FIRST: i16 = -40;

#[repr(i16)]
#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord, Hash)]
enum Signal {
    Late(u8) = 30,
    Early { by: u32, why: String } = FIRST,
    Next,
    OnTime = 10,
    Lost(u8, u8),
}

impl Signal {
    fn code(&self) -> i16 {
        match self {
            Signal::Late(_) => 30,
            Signal::Early { .. } => FIRST,
            Signal::Next => FIRST + 1,
            Signal::OnTime => 10,
            Signal::Lost(..) => 11,
        }
    }
}

#[repr(C, u8)]
#[derive(Debug, Default, Clone, Copy)]
enum Frame {
    Data([u8; 2]) = 0x10,
    #[default]
    Ping = 1,
    Wide {
        len: u16,
    } = Frame::WIDE,
}

impl Frame {
    const WIDE: u8 = 0x20 | 0x0f;
}

fn hashed(signal: &Signal) -> u64 {
    let mut hasher = DefaultHasher::new();
    signal.hash(&mut hasher);
    hasher.finish()
}

fn main() {
    let early = Signal::Early {
        by: 5,
        why: "wind".to_string(),
    };
    let all = [
        Signal::Lost(1, 2),
        Signal::Late(7),
        Signal::OnTime,
        early.clone(),
        Signal::Late(3),
        Signal::Next,
    ];
    let mut codes: Vec<i16> = all.iter().map(|signal| signal.code()).collect();
    println!("{codes:?}");
    codes.sort();
    println!("{codes:?}");

    let sorted: BTreeSet<&Signal> = all.iter().collect();
    for signal in &sorted {
        println!("{signal:?}");
    }
    println!(
        "{} {}",
        early < Signal::Next,
        Signal::Late(0) > Signal::Lost(9, 9)
    );
    println!("{:?}", Signal::Late(1).partial_cmp(&Signal::Late(0)));
    println!("{}", hashed(&all[1]) == hashed(&Signal::Late(7)));
    println!("{}", discriminant(&all[1]) == discriminant(&all[4]));
    println!("{}", discriminant(&all[0]) == discriminant(&all[4]));

    let frames = [
        Frame::Data([1, 2]),
        Frame::default(),
        Frame::Wide { len: 300 },
    ];
    for frame in frames {
        match frame {
            Frame::Data([a, b]) => println!("data {a} {b}"),
            Frame::Wide { len } if len > 255 => println!("wide {len} {}", Frame::WIDE),
            other => println!("{other:?}"),
        }
    }
}
