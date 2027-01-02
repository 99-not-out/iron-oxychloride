// What is done with an array that is a part of a row: it is read into and out
// of, hashed, matched, kept in a struct, and copied into what owns its things.

use std::hash::{DefaultHasher, Hash, Hasher};
use std::io::{Cursor, Read, Write};
use std::rc::Rc;

struct Fields<'a> {
    left: &'a [u8],
}

impl<'a> Fields<'a> {
    fn take<const N: usize>(&mut self) -> Option<&'a [u8; N]> {
        let (head, left) = self.left.split_first_chunk()?;
        self.left = left;
        Some(head)
    }

    fn number(&mut self) -> Option<u32> {
        self.take().map(|bytes| u32::from_le_bytes(*bytes))
    }
}

trait Told {
    fn told(&self) -> String;
}

impl Told for &mut [i32; 2] {
    fn told(&self) -> String {
        format!("lent, {} first", self[0])
    }
}

impl Told for [i32; 2] {
    fn told(&self) -> String {
        format!("{} last", self[1])
    }
}

fn verb(line: &[u8]) -> &'static str {
    match line.first_chunk::<3>() {
        Some(b"GET") => "get",
        Some([b'P', rest @ ..]) if rest == b"UT" => "put",
        Some([a, .., c]) if a == c => "the same at both ends",
        Some(_) => "another",
        None => "short",
    }
}

fn hash<T: Hash + ?Sized>(thing: &T) -> u64 {
    let mut hasher = DefaultHasher::new();
    thing.hash(&mut hasher);
    hasher.finish()
}

fn clear_first<T: AsMut<[u8]>>(mut row: T) {
    row.as_mut()[0] = 0;
}

fn scale<const N: usize>(row: &mut [f64; N]) -> f64 {
    let length = row.iter().map(|x| x * x).sum::<f64>().sqrt();
    row.iter_mut().for_each(|x| *x /= length);
    length
}

#[derive(Clone, Copy, Debug, PartialEq)]
struct View<'a> {
    at: &'a [u8; 2],
    n: u8,
}

fn main() {
    let data: Vec<u8> = (1..=11).collect();
    let mut fields = Fields { left: &data };
    let tag = fields.take::<2>();
    println!(
        "{:?} {:?} {:?}",
        fields.number(),
        fields.number(),
        fields.number()
    );
    println!("{tag:?} {:?}", fields.left);

    // what owns a copy of it is changed by nobody else
    let mut row = vec![1u8, 2, 3, 4, 5];
    let part: &mut [u8; 3] = (&mut row[1..4]).try_into().unwrap();
    let mut grown = part.to_vec();
    let from = Vec::from(*part);
    let (boxed, shared) = (Box::new(*part), Rc::new(*part));
    let twice = [*part, *part];
    let paired = (Some(*part), 1);
    part[0] = 90;
    grown.push(7);
    println!("{grown:?} {from:?} {boxed:?} {shared:?} {twice:?} {paired:?}");
    println!("{part:?}");

    // what a slice does
    part.sort_by(|a, b| b.cmp(a));
    part.rotate_left(1);
    part[..2].copy_from_slice(&[8, 9]);
    let (a, b) = part.split_at_mut(1);
    a.swap_with_slice(&mut b[1..]);
    println!("{:?} {:?}", part.iter().max(), part.binary_search(&10));
    println!("{row:?}");

    // it is read into, and written out of
    let mut block = [0u8; 8];
    let mut source = Cursor::new(b"abcdefgh".to_vec());
    let part: &mut [u8; 3] = block[2..].first_chunk_mut().unwrap();
    source.read_exact(part).unwrap();
    source.read_exact(&mut part[..1]).unwrap();
    let mut out = Vec::new();
    out.write_all(block.last_chunk::<4>().unwrap()).unwrap();
    out.extend(block.first_chunk::<4>().unwrap());
    println!("{out:?} {:?}", std::str::from_utf8(&block[2..5]));

    let part: &[u8; 2] = row[1..3].try_into().unwrap();
    println!(
        "{} {}",
        hash(part) == hash(&[row[1], row[2]]),
        hash(&part) == hash(part)
    );
    let view = View { at: part, n: 1 };
    let copy = view;
    println!(
        "{view:?} {} {}",
        copy == view.clone(),
        std::ptr::eq(copy.at, view.at)
    );
    clear_first(row[2..].first_chunk_mut::<2>().unwrap());
    println!("{row:?}");

    for line in ["GET /", "PUT", "abcd", "aba", "x"] {
        println!("{}", verb(line.as_bytes()));
    }

    let mut numbers = [1, 2, 3, 4, 5];
    let pair: &mut [i32; 2] = numbers.last_chunk_mut().unwrap();
    println!("{}; {}", (&pair).told(), (*pair).told());
    let object: &dyn Told = pair;
    println!("{}", object.told());

    // through a closure, and in an Option
    let mut lent = numbers.first_chunk_mut::<2>();
    let mut add = |n: i32| {
        if let Some(pair) = &mut lent {
            for x in pair.iter_mut() {
                *x += n;
            }
        }
    };
    add(1);
    add(10);
    println!("{:?}", lent.map(|pair| *pair));
    for x in numbers.first_chunk_mut::<3>().unwrap() {
        *x -= 1;
    }
    println!("{numbers:?}");
    let ordered = match *numbers.first_chunk::<2>().unwrap() {
        [a, b] if a < b => [b, a],
        both => both,
    };
    println!("{ordered:?}");

    let mut lengths = vec![3.0, 4.0, 0.0, 8.0];
    let first = scale::<2>((&mut lengths[..2]).try_into().unwrap());
    println!("{first} {} {lengths:?}", scale(&mut [6.0, 8.0]));
}
