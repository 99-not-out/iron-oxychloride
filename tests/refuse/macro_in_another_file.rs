// What is wrong with a macro is said of the file that the macro is in,
// though it is another file that calls it; and what is wrong with a call is
// said of the file that the call is in.

#[macro_use]
mod splices;

fn tucks() -> i32 {
    eye_splice!(1, 2; 3)
}

fn strands() -> i32 {
    short_splice!(4 5)
}

fn main() {
    println!("{} {} {}", tucks(), strands(), splices::whipped());
    println!("{}", bare());
}

fn bare() -> i32 {
    wormed!()
}
