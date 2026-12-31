//! What `chunks_exact` and the others leave over, and a row in a Box that
//! becomes an array in a Box.

fn sum_of_words(bytes: &[u8]) -> (u32, usize) {
    let mut words = bytes.chunks_exact(4);
    let mut sum = 0u32;
    for word in words.by_ref() {
        sum = sum.wrapping_add(u32::from_le_bytes(word.try_into().unwrap()));
    }
    (sum, words.remainder().len())
}

struct Table {
    held: Box<[u16; 8]>,
}

impl Table {
    fn new() -> Table {
        Table {
            held: vec![0; 8].into_boxed_slice().try_into().unwrap(),
        }
    }
}

fn main() {
    let row = [1, 2, 3, 4, 5, 6, 7];
    let threes = row.chunks_exact(3);
    println!("{:?} {}", threes.remainder(), threes.len());
    let mut threes = row.chunks_exact(3);
    let mut sum = 0;
    while let Some(three) = threes.next() {
        sum += three[0] * three[2];
    }
    println!("{} {:?}", sum, threes.remainder());
    println!("{:?}", row.chunks_exact(7).remainder());
    println!("{:?}", row.chunks_exact(9).remainder());

    let mut twos = row.rchunks_exact(2);
    println!("{:?} {:?} {}", twos.next(), twos.remainder(), twos.len());

    let mut changed = row;
    let mut fours = changed.chunks_exact_mut(4);
    for four in fours.by_ref() {
        four[0] = 0;
    }
    fours.into_remainder()[0] = 50;
    println!("{changed:?}");
    changed.rchunks_exact_mut(5).into_remainder().fill(9);
    println!("{changed:?}");
    println!("{:?}", sum_of_words(b"hello world"));

    let four: Box<[u16; 4]> = vec![7u16; 4].into_boxed_slice().try_into().unwrap();
    println!("{:?} {}", four, four.len());
    let three: Result<Box<[u16; 3]>, _> = vec![7u16; 4].into_boxed_slice().try_into();
    println!("{three:?}");
    let two: Result<Box<[u8; 2]>, Vec<u8>> = vec![1u8, 2].try_into();
    println!("{two:?}");
    let two = <Box<[String; 2]>>::try_from(vec![String::from("a")]);
    println!("{two:?}");

    let mut table = Table::new();
    table.held[3] = 5;
    table.held.swap(3, 7);
    println!("{:?}", table.held);
}
