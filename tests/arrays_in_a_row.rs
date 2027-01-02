// An array behind a reference may be a part of a longer row: what is written
// through it is written there.

use std::cell::Cell;
use std::collections::HashMap;
use std::fmt::Debug;

fn put(bytes: &mut [u8], at: usize, number: u32) {
    let four: &mut [u8; 4] = (&mut bytes[at..at + 4]).try_into().unwrap();
    *four = number.to_be_bytes();
}

fn get(bytes: &[u8], at: usize) -> u32 {
    let four: &[u8; 4] = bytes[at..at + 4].try_into().unwrap();
    u32::from_be_bytes(*four)
}

fn double(three: &mut [i32; 3]) -> i32 {
    for n in three.iter_mut() {
        *n *= 2;
    }
    three[0] += 1;
    three.iter().sum()
}

fn told<T: Debug, const N: usize>(row: &[T; N]) -> String {
    format!("{N}:{row:?}")
}

fn larger<'a>(a: &'a mut [u8; 2], b: &'a mut [u8; 2]) -> &'a mut [u8; 2] {
    if a[0] > b[0] {
        a
    } else {
        b
    }
}

struct Writer<'a> {
    block: &'a mut [u8; 4],
    used: usize,
}

impl Writer<'_> {
    fn push(&mut self, byte: u8) {
        self.block[self.used] = byte;
        self.used += 1;
    }

    fn block(&self) -> [u8; 4] {
        *self.block
    }
}

trait Wipe {
    fn wipe(&mut self);
}

impl<const N: usize> Wipe for [u8; N] {
    fn wipe(&mut self) {
        *self = [0; N];
    }
}

#[derive(Debug, Clone, PartialEq, Default)]
struct Word(String);

fn main() {
    // numbers in bytes
    let mut bytes = vec![0u8; 10];
    put(&mut bytes, 3, 0xdead_beef);
    println!("{bytes:x?} {:x}", get(&bytes, 3));

    // one that is not as long
    let short: Result<&[u8; 4], _> = bytes[..3].try_into();
    println!("{short:?} {}", short.unwrap_err());
    println!("{}", <&mut [u8; 2]>::try_from(&mut bytes[..3]).is_err());

    // it is handed on, looked into and written as any other is
    let mut row = [1, 2, 3, 4, 5, 6, 7];
    let part = <&mut [i32; 3]>::try_from(&mut row[2..5]).unwrap();
    println!("{} {}", double(part), told(part));
    let [first, .., last] = part;
    std::mem::swap(first, last);
    println!("{row:?}");

    // copied out of it, it is an array of its own
    let part: &mut [i32; 2] = row.first_chunk_mut().unwrap();
    let kept = *part;
    let cloned = part.clone();
    let was = std::mem::replace(part, [8, 9]);
    part[1] += 1;
    println!("{kept:?} {cloned:?} {was:?} {row:?}");
    println!(
        "{:?} {row:?}",
        std::mem::take(row.last_chunk_mut::<2>().unwrap())
    );

    // two at once, and one of the two
    let (left, right) = row.split_at_mut(3);
    let a: &mut [i32; 3] = left.try_into().unwrap();
    let b: &mut [i32; 4] = right.try_into().unwrap();
    std::mem::swap(&mut a[0], &mut b[3]);
    a.reverse();
    b.sort();
    println!("{row:?}");
    let mut pairs = [3, 1, 4, 2];
    let (a, b) = pairs.split_first_chunk_mut::<2>().unwrap();
    larger(a, b.try_into().unwrap())[1] = 77;
    println!("{pairs:?}");
    let (rest, end) = pairs.split_last_chunk_mut::<3>().unwrap();
    rest[0] = 10;
    *end = [20, 30, 40];
    println!("{:?}", pairs.split_last_chunk_mut::<5>());
    println!("{pairs:?}");
    pairs.as_mut_slice().as_mut_array::<4>().unwrap()[3] = 50;
    println!("{:?}", pairs[1..].as_mut_array::<4>());
    println!("{pairs:?}");

    // in a struct, and behind a trait
    let mut writer = Writer {
        block: bytes[5..].first_chunk_mut().unwrap(),
        used: 1,
    };
    writer.push(3);
    writer.push(4);
    let block = writer.block();
    writer.block[0] = 1;
    println!("{block:?} {bytes:?}");
    bytes.last_chunk_mut::<4>().unwrap().wipe();
    let wiped: &mut dyn Wipe = bytes.first_chunk_mut::<4>().unwrap();
    wiped.wipe();
    println!("{bytes:?}");

    // every second one, each in a thread of its own
    let mut table = [0u32; 8];
    std::thread::scope(|scope| {
        for (i, part) in table.chunks_exact_mut(4).enumerate() {
            let part: &mut [u32; 4] = part.try_into().unwrap();
            scope.spawn(move || {
                part[i] = 1;
                part[3] = i as u32 + 7;
            });
        }
    });
    println!("{table:?}");

    // things that are no numbers
    let mut words: Vec<Word> = ["a", "b", "c", "d"].map(|w| Word(w.to_string())).into();
    let two: &mut [Word; 2] = (&mut words[1..3]).try_into().unwrap();
    two[0].0.push('!');
    let copy = two.clone();
    *two = [Word::default(), Word("z".into())];
    println!(
        "{words:?} {copy:?} {}",
        copy == [Word("b!".into()), Word("c".into())]
    );
    let mut grid = [[1, 2], [3, 4], [5, 6]];
    let lower: &mut [[i32; 2]; 2] = grid.last_chunk_mut().unwrap();
    lower[0][1] = 0;
    lower.swap(0, 1);
    println!("{grid:?}");

    // none is a copy: a change made elsewhere shows, and it is where it was
    let cells = vec![Cell::new(1), Cell::new(2), Cell::new(3)];
    let end: &[Cell<i32>; 2] = cells[1..].try_into().unwrap();
    cells[2].set(30);
    end[0].set(20);
    println!("{cells:?} {end:?} {}", std::ptr::eq(&end[0], &cells[1]));
    println!(
        "{}",
        cells.first_chunk::<2>().unwrap().as_ptr() == cells.as_ptr()
    );

    // looked up, compared and ordered as an array is
    let mut seen: HashMap<[u8; 2], usize> = HashMap::new();
    for pair in b"abbaab".chunks_exact(2) {
        let pair: &[u8; 2] = pair.try_into().unwrap();
        *seen.entry(*pair).or_default() += 1;
    }
    let text = b"xaby";
    let middle: &[u8; 2] = text[1..3].try_into().unwrap();
    println!(
        "{:?} {} {}",
        seen.get(middle),
        middle == b"ab",
        middle < b"b0"
    );
    println!("{:?}", middle.map(|b| b as char));
    println!("{:?}", middle.iter().zip(*middle).collect::<Vec<_>>());
}
