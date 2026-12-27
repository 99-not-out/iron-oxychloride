// A row taken a few at a time: from the front and from the back, with or without the odd
// ones at the end, to look at and to change.

fn main() {
    let planks = [12u32, 7, 30, 4, 19, 8, 25];
    for part in planks.chunks(3) {
        print!("{:?} ", part);
    }
    println!();
    for part in planks.chunks_exact(3) {
        print!("{:?} ", part);
    }
    println!();
    for part in planks.rchunks(3) {
        print!("{:?} ", part);
    }
    println!();
    let sums: Vec<u32> = planks.chunks(2).rev().map(|pair| pair.iter().sum()).collect();
    println!("{:?} {} {}", sums, planks.chunks(2).len(), planks.chunks_exact(2).len());
    println!("{:?}", planks.chunks(3).last());
    println!("{:?} {:?}", planks.chunks_exact(4).next(), planks.chunks_exact(8).next());
    println!("{:?}", planks.windows(3).rev().map(|w| w[1]).collect::<Vec<_>>());
    println!("{} {}", planks.windows(3).len(), planks.windows(9).count());
    println!("{:?}", planks.chunks(3).nth(1).map(|part| part.len()));
    println!("{:?}", planks.chunks(7).collect::<Vec<_>>());
    println!("{:?}", planks.rchunks(4).map(|part| part[0]).collect::<Vec<_>>());

    let mut tiles = vec![1i16, 2, 3, 4, 5, 6, 7, 8];
    for (row, part) in tiles.chunks_mut(3).enumerate() {
        for tile in part.iter_mut() {
            *tile += 10 * row as i16;
        }
        part.reverse();
    }
    println!("{:?}", tiles);
    for pair in tiles.chunks_exact_mut(3) {
        pair.swap(0, 2);
        pair[1] = 0;
    }
    println!("{:?}", tiles);
    let mut names = vec![String::from("a"), String::from("b"), String::from("c")];
    for part in names.chunks_mut(2) {
        part[0].push('!');
    }
    println!("{:?}", names);
    let text = "tongue and groove";
    let cut: Vec<&str> = text.as_bytes().chunks(6).map(|c| std::str::from_utf8(c).unwrap()).collect();
    println!("{:?}", cut);
    let nothing: [u8; 0] = [];
    println!("{} {}", nothing.chunks(4).count(), nothing.chunks_exact(4).count());
}
