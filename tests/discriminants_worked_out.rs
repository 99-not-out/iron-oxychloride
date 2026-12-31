//! The number of a variant may be anything that a constant may be: another
//! constant, a cast, arithmetic. The next variant counts on from it.

const BASE: i32 = -4;

mod steps {
    pub const STEP: u8 = 3;
    pub const WIDE: isize = 1 << 20;
}

#[repr(i8)]
#[derive(Debug, Clone, Copy, PartialEq)]
enum Status {
    Stuck = BASE as i8,
    Bad,
    Late = BASE as i8 + 3,
    Done = 0,
    More = i8::MAX,
}

#[repr(u8)]
#[derive(Clone, Copy)]
enum Flag {
    A = 1 << 0,
    B = 1 << steps::STEP,
    C = steps::STEP | 0x40,
    D = b'z',
    E = 'q' as u8,
    F = !0,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
enum Wide {
    Low = -(2 + 3) * 4,
    Next,
    High = steps::WIDE,
    Higher,
}

impl Status {
    const ALL: [Status; 5] = [
        Status::Stuck,
        Status::Bad,
        Status::Late,
        Status::Done,
        Status::More,
    ];

    fn of(code: i8) -> Option<Status> {
        Status::ALL.into_iter().find(|status| *status as i8 == code)
    }
}

fn main() {
    for status in Status::ALL {
        println!("{status:?} {} {}", status as i8, status as i32 as u8);
    }
    println!("{:?} {:?}", Status::of(-3), Status::of(7));
    let flags = [Flag::A, Flag::B, Flag::C, Flag::D, Flag::E, Flag::F];
    println!("{:?}", flags.map(|flag| flag as u8));
    println!(
        "{} {} {} {}",
        Wide::Low as i32,
        Wide::Next as i32,
        Wide::High as i32,
        Wide::Higher as i64
    );
    println!("{}", Wide::Next < Wide::High);
}
