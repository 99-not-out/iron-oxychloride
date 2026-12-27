// How long an array is, said by name: by constants that are declared further on, in other
// modules, and worked out from one another.

type Shelf = [Jar; PER_SHELF];
type Larder = [Shelf; SHELVES];
type Words = [u64; BLOCK / WORD_BYTES];
type Fill = fn(u8) -> [u8; store::WIDE];

const SHELVES: usize = PER_SHELF - 1;
const PER_SHELF: usize = 3;
const BLOCK: usize = 64;
const WORD_BYTES: usize = (u64::BITS as usize) / 8;
const HALF: usize = BLOCK >> 1;
const ODD: usize = (BLOCK + 1) % 7;
const SMALL: u8 = 5;

type Jar = u16;

mod store {
    pub const WIDE: usize = super::PER_SHELF * 2 + 1;
    pub const DEEP: usize = WIDE - self::NARROW;
    const NARROW: usize = 4;

    pub type Grid = [[bool; WIDE]; DEEP];

    pub fn grid() -> Grid {
        [[false; WIDE]; DEEP]
    }
}

struct Pantry {
    larder: Larder,
    spare: [Jar; SMALL as usize],
    bits: [bool; 1 << 3],
}

fn filled(with: u8) -> [u8; store::WIDE] {
    [with; store::WIDE]
}

fn empty_words() -> Words {
    [0; BLOCK / WORD_BYTES]
}

fn total(larder: &Larder) -> u32 {
    larder.iter().flatten().map(|&jar| jar as u32).sum()
}

fn main() {
    let mut pantry = Pantry { larder: [[1; PER_SHELF]; SHELVES], spare: [9; SMALL as usize], bits: [true; 8] };
    pantry.larder[1][2] = 40;
    println!("{} {} {}", total(&pantry.larder), pantry.larder.len(), pantry.larder[0].len());
    println!("{:?} {}", pantry.spare, pantry.bits.len());
    let fill: Fill = filled;
    println!("{:?}", fill(7));
    println!("{} {}", empty_words().len(), std::mem::size_of::<Words>());
    let grid = store::grid();
    println!("{} by {}", grid.len(), grid[0].len());
    let halves = [0u8; HALF];
    let odds = [1i8; ODD];
    println!("{} {} {}", halves.len(), odds.len(), odds.iter().map(|&n| n as i32).sum::<i32>());
    let shelf: Shelf = [2, 4, 6];
    let again: [Jar; 3] = shelf;
    println!("{:?} {}", again, std::mem::size_of::<Shelf>());
}
