// Where an enum has variants with fields, its variants are numbered only if it
// says what type the numbers are of; and a value of one is no number.

enum Signal {
    Late(u8) = 3,
    OnTime = 1,
}

#[repr(C)]
#[derive(Clone)]
enum Frame {
    Ping = 4,
    Data { len: u16 },
}

#[repr(u8)]
enum Mark {
    Dot(u8) = 2,
    Dash = 1,
    Gap { wide: bool },
}

#[repr(u8)]
enum Last {
    One(u8) = 255,
    More,
}

#[repr(u8)]
enum Kind {
    Small = 7,
    Large(u64) = 9,
}

fn main() {
    let kind = Kind::Small;
    println!("{}", kind as u8);
}
