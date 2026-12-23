fn bump(x: u8) -> u8 {
    x + 1
}

fn main() {
    println!("{}", bump(254));
    println!("{}", bump(255));
    println!("never printed");
}
