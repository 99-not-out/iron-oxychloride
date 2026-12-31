// A length, and what a const parameter is given, may be made with functions of
// the library's: a power, the size of a type, how long a constant row is.

use std::mem;

const SAILS: [&str; 3] = ["jib", "main", "mizzen"];
const FLAGS: &[char] = &['A', 'B', 'C', 'D'];
const NAME: &str = "Père Noël";
const MARK: &[u8] = b"ok!";

const COUNT: usize = SAILS.len();
const BITS: usize = usize::BITS as usize;
const DEPTH: usize = 2_usize.pow(3) - 1;
const BYTES: usize = 100_usize.rem_euclid(16) + if BITS > 32 { 9 } else { 5 };

static SEEN: [bool; COUNT] = [false; COUNT];

struct Header {
    magic: [u8; mem::size_of::<u32>()],
    rest: [u8; HEADER - mem::size_of::<u32>()],
    flags: [bool; FLAGS.len()],
}

const HEADER: usize = 16;

struct Ring<const SLOTS: usize> {
    slots: [u8; SLOTS],
}

impl<const SLOTS: usize> Ring<SLOTS> {
    const EVEN: bool = SLOTS.is_power_of_two();
    const SHIFT: u32 = SLOTS.trailing_zeros();

    fn new() -> Self {
        Ring { slots: [0; SLOTS] }
    }
}

struct Field<const P: u64>;

impl<const P: u64> Field<P> {
    fn largest(&self) -> u64 {
        P - 1
    }
}

fn main() {
    println!(
        "{} {} {}",
        SEEN.len(),
        [0u8; BITS].len(),
        [0u8; DEPTH].len()
    );
    println!("{} {}", [0u8; BYTES].len(), [1u8; SAILS.len() * 2].len());
    println!("{} {}", [0u8; NAME.len()].len(), [0u8; MARK.len()].len());
    println!("{}", [0u8; usize::pow(2, 4)].len());

    let header = Header {
        magic: *b"clru",
        rest: [0; 12],
        flags: [true; 4],
    };
    println!(
        "{:?} {} {}",
        header.magic,
        header.rest.len(),
        header.flags.len()
    );

    let ring = Ring::<{ 4_usize.pow(2) }>::new();
    println!(
        "{} {} {}",
        ring.slots.len(),
        Ring::<16>::EVEN,
        Ring::<16>::SHIFT
    );
    println!("{}", Ring::<{ SAILS.len() }>::EVEN);
    println!(
        "{}",
        Ring::<{ mem::size_of::<(u8, u16)>() }>::new().slots.len()
    );

    const LARGE: u64 = 2_u64.pow(63) - 25;
    type Large = Field<LARGE>;
    let large: Large = Field;
    println!("{}", large.largest());
}
