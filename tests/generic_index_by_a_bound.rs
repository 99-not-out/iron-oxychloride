// `row[i]` in generic code, where all that is known of the row is a bound: `Index` says
// what it is indexed by and what comes of it, and `IndexMut` that it may be written through.

use std::collections::HashMap;
use std::ops::{Index, IndexMut, Range};

struct Ring {
    beads: Vec<char>,
}

impl Index<usize> for Ring {
    type Output = char;
    fn index(&self, at: usize) -> &char {
        &self.beads[at % self.beads.len()]
    }
}

impl IndexMut<usize> for Ring {
    fn index_mut(&mut self, at: usize) -> &mut char {
        let n = self.beads.len();
        &mut self.beads[at % n]
    }
}

fn at<C, T>(row: &C, i: usize) -> T
where
    C: Index<usize, Output = T> + ?Sized,
    T: Copy,
{
    row[i]
}

fn ends<C>(row: &C, last: usize) -> (&C::Output, &C::Output)
where
    C: Index<usize> + ?Sized,
{
    (&row[0], &row[last])
}

fn put<C: IndexMut<usize>>(row: &mut C, i: usize, value: C::Output)
where
    C::Output: Sized,
{
    row[i] = value;
}

fn bumped<C>(mut row: C, i: usize) -> C
where
    C: IndexMut<usize, Output = u32>,
{
    row[i] += 10;
    row[i] *= 2;
    row
}

fn middle<C, T>(row: &C, span: Range<usize>) -> usize
where
    C: Index<Range<usize>, Output = [T]> + ?Sized,
{
    row[span].len()
}

fn named<'a, M>(names: &'a M, key: &'a str) -> &'a M::Output
where
    M: Index<&'a str>,
{
    &names[key]
}

fn main() {
    let row = vec![3, 5, 8];
    println!("{} {} {}", at(&row, 1), at(&row[..], 2), at(&[1.5, 2.5], 0));
    let ring = Ring { beads: vec!['a', 'b', 'c'] };
    println!("{} {} {:?}", at(&ring, 1), at(&ring, 5), ends(&ring, 2));
    println!("{:?} {:?}", ends(&row, 2), ends("xyz".as_bytes(), 2));

    let mut ring = ring;
    put(&mut ring, 4, 'z');
    let mut row = row;
    put(&mut row, 0, 30);
    println!("{:?} {:?}", ring.beads, row);
    println!("{:?} {:?}", bumped(vec![1u32, 2], 1), bumped([7u32; 2], 0));
    println!("{} {}", middle(&row, 1..3), middle(&[0u8; 9][..], 2..4));

    let mut names: HashMap<&str, u8> = HashMap::new();
    names.insert("ada", 36);
    println!("{}", named(&names, "ada"));
}
