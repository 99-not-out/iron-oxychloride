// A crate that is not here cannot be asked for: only the library's own are.
extern crate rigging;

fn main() {
    let spare = rigging::Spar::new(40);
    println!("{}", spare.feet());
}
