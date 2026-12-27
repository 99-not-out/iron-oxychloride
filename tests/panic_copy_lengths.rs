// A row that is copied into has to be as long as the row that is copied from.

fn main() {
    let mut rack = [0u16; 4];
    let reels = vec![3u16, 5, 8];
    println!("copying {} reels into a rack of {}", reels.len(), rack.len());
    rack.copy_from_slice(&reels);
    println!("{:?}", rack);
}
