// A call of a macro that there is none of is said once, where it stands:
// and no more is said of it for each copy that is made of the generic code
// around it, a function with a type parameter or a trait's default method.

fn lashed<T: Copy>(line: T) -> (T, T) {
    let both: (T, T) = splice!(line);
    both
}

trait Rig {
    fn sails(&self) -> u32;

    fn spread(&self) -> u32 {
        let area: u32 = reckon!(self.sails());
        area
    }
}

struct Sloop;

impl Rig for Sloop {
    fn sails(&self) -> u32 {
        2
    }
}

fn main() {
    println!("{:?} {}", lashed(3), Sloop.spread());
}
