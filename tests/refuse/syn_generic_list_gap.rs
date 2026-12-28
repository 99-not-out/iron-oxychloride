// One comma may follow the last of the types that a path is given, and no
// more than one: there is to be a type between two commas.

fn main() {
    let tally = "6".parse::<u8,,>();
    println!("{:?}", tally);
}
