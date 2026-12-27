// A row that is only looked at is split no further along than it goes either.

fn main() {
    let planks = [9u8, 7, 5];
    let (kept, cut) = planks.split_at(3);
    println!("{:?} {:?}", kept, cut);
    let along = planks.len() + 2;
    let (kept, cut) = planks.split_at(along);
    println!("{:?} {:?}", kept, cut);
}
