fn main() {
    println!(
        "{} of {:?}",
        yard::riveted(1).len(),
        std::env::args().skip(1).collect::<Vec<_>>()
    );
    std::process::exit(3);
}
