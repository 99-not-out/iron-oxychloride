// One value seen as a row of one; a row split where nobody looks; a row of
// clones; and a pointer to a row, asked how long it is.
use std::ptr::NonNull;
use std::{array, slice};

fn halves(row: &[u8]) -> (&[u8], &[u8]) {
    // SAFETY: the half of a length is no more than it
    unsafe { row.split_at_unchecked(row.len() / 2) }
}

fn main() {
    let depth = 9;
    println!(
        "{depth} {:?} {:?}",
        slice::from_ref(&depth),
        array::from_ref(&depth)
    );

    println!("{:?}", halves(b"abcde"));
    let mut all = vec![1, 2, 3, 4];
    // SAFETY: there are four
    let (fore, aft) = unsafe { all.split_at_mut_unchecked(1) };
    fore[0] = aft[2];
    aft[0] = 9;
    println!("{all:?}");

    let names: [String; 3] = array::repeat("mate".to_string());
    println!("{names:?}");

    let held = NonNull::from(&mut all[1..]);
    println!("{} {}", held.len(), held.is_empty());
}
