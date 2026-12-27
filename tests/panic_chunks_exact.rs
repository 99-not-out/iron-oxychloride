// A row is not taken none at a time.

fn main() {
    let studs = [3u8, 4, 5];
    println!("{}", studs.chunks_exact(3).count());
    let by = studs.len() - 3;
    println!("{}", studs.chunks_exact(by).count());
}
