// A slice of a Vec costs what it is long, however many were cut from the same Vec before it:
// three million of them, here, and the same again to write through.

fn tally(row: &[u32]) -> u64 {
    let mut sum = 0u64;
    let mut at = 0;
    while at < row.len() {
        let piece = &row[at..at + 1];
        sum += piece[0] as u64 + piece.len() as u64;
        at += 1;
    }
    sum
}

fn main() {
    let row: Vec<u32> = (0..3_000_000).collect();
    println!("{}", tally(&row));

    let mut cells = vec![0u8; 3_000_000];
    for at in 0..cells.len() / 3 {
        let part = &mut cells[at * 3..at * 3 + 3];
        part[1] = (at % 7) as u8;
        part.swap(0, 1);
    }
    let seen: u64 = cells.iter().map(|c| *c as u64).sum();
    println!("{} {:?} {:?}", seen, &cells[..7], &cells[cells.len() - 4..]);

    // a slice of a slice, and of a slice of that
    let inner = &row[10..30];
    let innermost = &inner[5..15][2..4];
    println!("{:?} {} {:?}", innermost, inner.len(), &row[..0]);

    // what is written through a slice is in the Vec, which may grow once the slice is done with
    let mut grown: Vec<String> = vec![String::from("a"), String::from("b"), String::from("c")];
    {
        let middle = &mut grown[1..];
        middle[0].push('!');
        middle.reverse();
        let (left, right) = middle.split_at_mut(1);
        std::mem::swap(&mut left[0], &mut right[0]);
    }
    for n in 0..40 {
        grown.push(n.to_string());
    }
    let tail = &grown[grown.len() - 2..];
    println!("{:?} {:?} {}", &grown[..4], tail, grown.len());
    let copy = grown[1..3].to_vec();
    grown.truncate(2);
    grown.extend(copy.iter().rev().cloned());
    println!("{:?} {:?}", grown, copy);

    // of an array, and of the pieces of one
    let mut grid = [[0u8; 4]; 3];
    for (i, line) in grid.iter_mut().enumerate() {
        let part = &mut line[1..3];
        part[0] = i as u8 + 1;
        part[1] = 9;
    }
    let flat: Vec<u8> = grid.iter().flat_map(|line| line[..3].iter().copied()).collect();
    println!("{:?} {:?}", grid, flat);
    let windows: Vec<u32> = row[..6].windows(2).map(|w| w[0] + w[1]).collect();
    let chunks: Vec<usize> = row[..7].chunks(3).map(|c| c.len()).collect();
    println!("{:?} {:?}", windows, chunks);
}
