// What a trait that cannot be found would have given is not said to be
// missing as well: there is no knowing what it would have given.

struct Lamp;

fn carried(lamp: &dyn Portable) -> u32 {
    lamp.weight() + 1
}

fn trimmed<T: Wicked>(lamp: T) -> u32 {
    lamp.wick_length()
}

fn main() {
    println!("{} {}", carried(&Lamp), trimmed(Lamp));
}
