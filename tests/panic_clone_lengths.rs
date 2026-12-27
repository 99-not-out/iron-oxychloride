// A row that clones are put into has to be as long as the row they are clones of.

fn main() {
    let mut pegs = vec![String::from("oak")];
    let spare = [String::from("ash"), String::from("elm")];
    println!("{} pegs and {} spare", pegs.len(), spare.len());
    pegs.clone_from_slice(&spare);
    println!("{:?}", pegs);
}
