// A Vec, an array and a slice of the same things can be compared with each
// other, in any pairing.

fn crest(heights: &[u32]) -> &[u32] {
    let top = heights.iter().copied().max().unwrap_or(0);
    let at = heights.iter().position(|&h| h == top).unwrap_or(0);
    &heights[at..]
}

fn main() {
    let table = [31u32, 44, 52, 47];
    let logged = vec![31u32, 44, 52, 47];
    let none: [u32; 0] = [];

    println!("array and slice: {} {}", table == logged[..], logged[1..] == [44, 52, 47]);
    println!("vec and array: {} {}", logged == table, logged != [31, 44, 52, 48]);
    println!("vec and slice: {} {}", logged == &table[..], &table[1..3] == vec![44, 52]);
    println!("slices: {} {}", logged[..2] == table[..2], logged[2..] == table[..2]);
    println!("lengths count: {} {}", logged[..3] == table, crest(&logged) != vec![52]);
    println!("empty: {} {}", &none == &[][..], logged[..0] == none);

    let nested = vec![vec![1u8, 2], vec![3, 4]];
    println!("nested: {} {}", nested == [[1, 2], [3, 4]], nested[0] == [1, 3]);

    assert_eq!(&none, &[][..]);
    assert_eq!(logged, table);
    assert_eq!(crest(&table), [52, 47]);
    assert_ne!(logged[..3], table);
    assert_ne!(table, logged[1..]);
    println!("held");
}
