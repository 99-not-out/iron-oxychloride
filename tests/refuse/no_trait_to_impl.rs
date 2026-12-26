// An `impl` of a trait that cannot be found is said to be that, and the
// methods that it would have given are not said to be missing as well.

struct Beacon;

impl Flashing for Beacon {
    fn period(&self) -> u32 {
        15
    }
}

fn main() {
    println!("{}", Beacon.period() * 2);
}
