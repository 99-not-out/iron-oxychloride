// `<<` and `>>` on your own types call your `impl Shl` and `impl Shr`: by
// value or for a reference, by a number of whichever integer type the impl
// names, or by something that is no number at all. Numbers shift as they
// always did.

use std::ops::{Shl, ShlAssign, Shr, ShrAssign};

#[derive(Debug, Clone, PartialEq)]
struct Rack {
    pegs: Vec<u8>,
}

// to the left: the first few pegs are taken away
impl Shl<usize> for Rack {
    type Output = Rack;
    fn shl(mut self, by: usize) -> Rack {
        let gone = by.min(self.pegs.len());
        self.pegs.drain(..gone);
        self
    }
}

// to the right: empty pegs are put in front
impl Shr<usize> for Rack {
    type Output = Rack;
    fn shr(self, by: usize) -> Rack {
        let mut pegs = vec![0; by];
        pegs.extend(self.pegs);
        Rack { pegs }
    }
}

// a borrowed rack is left as it was
impl Shl<u8> for &Rack {
    type Output = Rack;
    fn shl(self, by: u8) -> Rack {
        Rack { pegs: self.pegs.iter().skip(by as usize).copied().collect() }
    }
}

impl Shr<&Rack> for &Rack {
    type Output = usize;
    fn shr(self, other: &Rack) -> usize {
        self.pegs.len().saturating_sub(other.pegs.len())
    }
}

// a number is shifted by a rack: by as many places as the rack has pegs
impl Shl<&Rack> for u32 {
    type Output = u32;
    fn shl(self, rack: &Rack) -> u32 {
        self << rack.pegs.len()
    }
}

// in place, it is what hangs on each peg that is shifted
impl ShlAssign<usize> for Rack {
    fn shl_assign(&mut self, by: usize) {
        for peg in self.pegs.iter_mut() {
            *peg <<= by;
        }
    }
}

impl ShrAssign<usize> for Rack {
    fn shr_assign(&mut self, by: usize) {
        for peg in self.pegs.iter_mut() {
            *peg >>= by;
        }
    }
}

// `feed << "line"` adds to the feed and hands it back, so that the calls chain
#[derive(Debug, Default)]
struct Feed {
    lines: Vec<String>,
}

impl Shl<&str> for Feed {
    type Output = Feed;
    fn shl(mut self, line: &str) -> Feed {
        self.lines.push(line.to_string());
        self
    }
}

impl Shl<u32> for Feed {
    type Output = Feed;
    fn shl(mut self, n: u32) -> Feed {
        self.lines.push(format!("#{n}"));
        self
    }
}

fn twice<T: Shl<usize, Output = T>>(x: T) -> T {
    x << 1 << 1
}

fn main() {
    let rack = Rack { pegs: vec![1, 2, 3, 4, 5] };
    println!("{:?}", rack.clone() << 2);
    println!("{:?}", rack.clone() >> 2);
    println!("{:?}", rack.clone() << 9);
    println!("{:?} {:?}", &rack << 1, &rack << 4u8);
    let short = &rack << 3;
    println!("{} {}", &rack >> &short, &short >> &rack);
    println!("{:?}", rack);
    println!("{} {}", 3u32 << &rack, 1u32 << &short);

    let mut laden = rack.clone();
    laden <<= 2;
    println!("{:?}", laden);
    laden >>= 3;
    println!("{:?}", laden);

    let feed = Feed::default() << "cast off" << 7 << "make fast";
    println!("{:?}", feed.lines);

    println!("{:?}", twice(rack));
    println!("{}", twice(3u32));

    // numbers, as before: what one is shifted by may be of another integer type
    let wide: u64 = 1;
    let by: u8 = 40;
    println!("{} {} {}", wide << by, 0xF0u8 >> 4, -16i32 >> 2);
    let mut bits = 1u16;
    bits <<= 3usize;
    bits >>= 1;
    println!("{}", bits);
}
