// What is wrong in the file of a module is said with what is wrong in this one.

mod chandlery;

fn main() {
    let rope = chandlery::Rope::new(40);
    println!("{}", rope.spliced());
    println!("{}", chandlery::tar());
    println!("{}", oakum);
}
