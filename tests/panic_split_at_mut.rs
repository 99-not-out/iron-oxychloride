// A row is split no further along than it goes.

fn main() {
    let mut planks = vec![9u8, 7, 5];
    let (kept, cut) = planks.split_at_mut(3);
    println!("{:?} {:?}", kept, cut);
    let (kept, cut) = planks.split_at_mut(4);
    println!("{:?} {:?}", kept, cut);
}
