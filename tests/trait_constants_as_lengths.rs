// How long an array is may be said by a constant that a trait gives a type,
// wherever a type is written: of a number as of a struct, in a field, a
// signature, an alias, a `static` and the types of the trait itself.

use std::mem::size_of;

// Used before any of what gives it is declared.
struct Manifest {
    digits: [u8; i128::ROOM],
    marks: [char; <Pallet as Stowed>::ROOM],
    twice: [u16; Pallet::ROOM * 2],
    spare: [u8; Crate::SPARE],
}

enum Parcel {
    Small([u8; bool::ROOM]),
    Large {
        rows: [[u8; bool::ROOM]; Pallet::ROOM],
    },
}

type Label = [u8; char::ROOM];

static BLANK: Label = [b'.'; char::ROOM];
const RULE: [i8; <bool as Stowed>::ROOM + 1] = [-1; 3];

trait Stowed {
    const ROOM: usize;
    const SPARE: usize = Self::ROOM + PADDING;
}

const PADDING: usize = 2;

struct Pallet;
struct Crate;

impl Stowed for Pallet {
    const ROOM: usize = 3;
}

impl Stowed for Crate {
    const ROOM: usize = Pallet::ROOM * 2;
}

impl Stowed for bool {
    const ROOM: usize = 2;
}

impl Stowed for char {
    const ROOM: usize = Crate::SPARE - 1;
    const SPARE: usize = 0;
}

// What a macro writes for each number: the length of what the trait calls
// `Digits` is the constant beside it.
trait Written: Copy {
    const ROOM: usize;
    type Digits: AsRef<[u8]>;
    fn digits(self) -> Self::Digits;
}

macro_rules! written {
    ($($number:ident)*) => { $(
        impl Written for $number {
            const ROOM: usize = $number::MAX.ilog10() as usize + 1;
            type Digits = [u8; Self::ROOM];
            fn digits(self) -> [u8; Self::ROOM] {
                let mut row = [b'0'; <$number as Written>::ROOM];
                let mut left = self;
                for place in row.iter_mut().rev() {
                    *place += (left % 10) as u8;
                    left /= 10;
                }
                row
            }
        }
    )* };
}

written!(u8 u16 u32 u64);

// Two traits with a ROOM for i128 would be one too many without a name.
impl Stowed for i128 {
    const ROOM: usize = <u64 as Written>::ROOM * 2;
}

// What the library has of that name comes first, and is asked for by it.
trait Limits {
    const MAX: u8;
    const MAX_10_EXP: i32;
    const LEAST: i32;
}

impl Limits for f32 {
    const MAX: u8 = 9;
    const MAX_10_EXP: i32 = Self::MAX_10_EXP;
    const LEAST: i32 = f32::MIN_10_EXP - Self::DIGITS as i32;
}

struct Powers {
    all: [u32; (f32::MAX_10_EXP - f32::LEAST + 1) as usize],
    named: [u8; <f32 as Limits>::MAX as usize],
    least: [u8; u8::MIN as usize + 1],
}

// A constant of a struct's own comes before a trait's.
struct Berth;

impl Berth {
    const ROOM: usize = 7;
}

impl Stowed for Berth {
    const ROOM: usize = 70;
}

struct Quay {
    own: [u8; Berth::ROOM],
    given: [u8; <Berth as Stowed>::ROOM],
    spare: [u8; Berth::SPARE],
}

// Of a trait with an argument, the impl with that one.
trait Packed<T> {
    const EACH: usize;
}

impl Packed<u8> for Crate {
    const EACH: usize = 8;
}

impl Packed<char> for Crate {
    const EACH: usize = size_of::<u32>() / 2;
}

struct Mixed {
    bytes: [u8; <Crate as Packed<u8>>::EACH],
    letters: [char; <Crate as Packed<char>>::EACH],
}

// An impl for many types, one of which a type's own impl is beside.
struct Stack<T>(T);

impl<T: Stowed> Stowed for Stack<T> {
    const ROOM: usize = T::ROOM * 10;
}

impl<T: Stowed> Stowed for [T; 2] {
    const ROOM: usize = T::ROOM * 2;
}

struct Piled {
    one: [u8; Stack::<Pallet>::ROOM],
    two: [u8; <Stack<Stack<bool>> as Stowed>::ROOM],
    pair: [u8; <[Crate; 2] as Stowed>::SPARE],
}

// Where a value is wanted among the types.
struct Row<const N: usize>([u8; N]);

struct Rows {
    first: Row<{ bool::ROOM }>,
    second: Row<{ <bool as Stowed>::ROOM + 3 }>,
}

fn width<const N: usize>(row: &[u8; N]) -> usize {
    N + row.len()
}

// As many as there are in a row that is such a constant itself.
trait Signals {
    const FLAGS: &'static [&'static str];
    const LAMPS: [char; 3] = ['r', 'g', 'w'];
}

impl Signals for Pallet {
    const FLAGS: &'static [&'static str] = &["alfa", "bravo", "echo", "golf"];
}

struct Shown {
    flags: [bool; Pallet::FLAGS.len()],
    lamps: [bool; <Pallet as Signals>::LAMPS.len() + 2],
}

// In modules, where each trait is called what its own `use` says.
mod yard {
    pub trait Sized2 {
        const SIDE: usize;
    }

    impl Sized2 for u8 {
        const SIDE: usize = 4;
    }

    pub struct Square {
        pub cells: [[u8; u8::SIDE]; u8::SIDE],
    }

    pub mod shed {
        use super::Sized2 as Measured;

        pub struct Half {
            pub cells: [u8; <u8 as Measured>::SIDE / 2],
        }
    }
}

use yard::Sized2 as _;

fn corner(cells: [u8; u8::SIDE]) -> u8 {
    cells[u8::SIDE - 1]
}

// A trait whose functions are written with such an array.
trait Stamps {
    fn stamp(&self, row: &mut [u8; bool::ROOM]) -> [u8; <Pallet as Stowed>::ROOM];
}

impl Stamps for Parcel {
    fn stamp(&self, row: &mut [u8; 2]) -> [u8; 3] {
        row[1] = match self {
            Parcel::Small(bytes) => bytes[0],
            Parcel::Large { rows } => rows[2][1],
        };
        [row[0], row[1], rule()]
    }
}

fn rule() -> u8 {
    RULE.iter().map(|each| each.unsigned_abs()).sum()
}

fn main() {
    let manifest = Manifest {
        digits: [1; i128::ROOM],
        marks: ['a', 'b', 'c'],
        twice: [5; 6],
        spare: [0; Crate::SPARE],
    };
    println!(
        "{} {:?} {:?} {}",
        manifest.digits.len(),
        manifest.marks,
        manifest.twice,
        manifest.spare.len()
    );
    println!("{}", String::from_utf8_lossy(&BLANK));

    for number in [0u8, 7, 255] {
        print!("{} ", String::from_utf8_lossy(&number.digits()));
    }
    println!("{:?}", 512u16.digits());
    println!("{}", String::from_utf8_lossy(&70_000u32.digits()));
    println!("{}", String::from_utf8_lossy(u64::MAX.digits().as_ref()));

    println!("{} {}", size_of::<Powers>(), size_of::<Quay>());
    let powers = Powers {
        all: [3; 82],
        named: [1; 9],
        least: [0],
    };
    println!(
        "{} {} {}",
        powers.all.len(),
        powers.named.len(),
        powers.least.len()
    );
    let quay = Quay {
        own: [0; 7],
        given: [1; 70],
        spare: [2; 72],
    };
    println!(
        "{} {} {}",
        quay.own.len(),
        quay.given.len(),
        quay.spare.len()
    );

    let mixed = Mixed {
        bytes: *b"lanterns",
        letters: ['x', 'y'],
    };
    println!("{} {:?}", mixed.bytes.len(), mixed.letters);
    let piled = Piled {
        one: [0; 30],
        two: [0; 200],
        pair: [0; 14],
    };
    println!(
        "{} {} {}",
        piled.one.len(),
        piled.two.len(),
        piled.pair.len()
    );

    let rows = Rows {
        first: Row([1, 2]),
        second: Row([0; 5]),
    };
    println!("{} {}", width(&rows.first.0), width(&rows.second.0));
    println!("{}", width::<{ Pallet::ROOM + 1 }>(&[9; 4]));

    let shown = Shown {
        flags: [true; 4],
        lamps: [false; 5],
    };
    println!("{} {}", shown.flags.len(), shown.lamps.len());

    let square = yard::Square {
        cells: [[1, 2, 3, 4]; 4],
    };
    let half = yard::shed::Half { cells: [6, 7] };
    println!("{} {:?}", corner(square.cells[3]), half.cells);

    let mut row = [8, 0];
    println!("{:?}", Parcel::Small([4, 5]).stamp(&mut row));
    let large = Parcel::Large {
        rows: [[1, 2], [3, 4], [5, 6]],
    };
    println!("{:?} {row:?}", large.stamp(&mut row));
}
