// A macro that another file of the crate exports is found before that file
// is read, by looking ahead for it. What is wrong with how it is defined is
// said once, of the file that it is in: not when it is looked ahead for and
// again when the file is read.

fn bent() -> u32 {
    reef!(2)
}

mod sail_loft;

fn main() {
    println!("{} {}", bent(), sail_loft::furled());
}
