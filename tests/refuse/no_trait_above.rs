// A trait that asks for another, which cannot be found: that is said, and
// what the other would have given is not said to be missing as well.

trait Charted: Surveyed {
    fn charted(&self) -> u32 {
        self.soundings() + 1
    }
}

struct Shoal;

impl Charted for Shoal {}

fn main() {
    println!("{}", Shoal.charted());
}
