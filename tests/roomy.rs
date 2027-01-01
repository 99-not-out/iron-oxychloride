// More at once than the gigabyte that SBCL has room for unless it is told
// otherwise. (An element of a Vec is a word here, whatever it is.)

fn main() {
    let rooms: Vec<Vec<u8>> = (0..3).map(|_| Vec::with_capacity(60_000_000)).collect();
    println!("{}", rooms.iter().all(|room| room.capacity() >= 60_000_000));

    let mut row = vec![0u64; 20_000_000];
    row[19_999_999] = 7;
    println!("{} {}", row.len(), row[0] + row[19_999_999]);
}
