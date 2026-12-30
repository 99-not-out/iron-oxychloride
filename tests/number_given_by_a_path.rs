// A number that is given to a method by the path of its type is of that type
// from the start: the method is the one that this type has, a trait's where
// it has none of its own.

trait Tally {
    fn doubled(self) -> Self;
    fn is_power_of_two(self) -> bool;
}

impl Tally for i64 {
    fn doubled(self) -> i64 {
        self * 2
    }

    fn is_power_of_two(self) -> bool {
        self > 0 && u64::is_power_of_two(self as u64)
    }
}

fn main() {
    println!("{} {}", i64::doubled(1 << 40), i64::MAX.count_ones());
    // (the unsigned types have a method of this name, and an i64 has the trait's)
    println!("{} {}", i64::is_power_of_two(64), i64::is_power_of_two(-64));
    println!("{} {}", u64::pow(2, 40), i64::abs(-5_000_000_000));
    println!("{} {}", i64::max(3_000_000_000, 4), u8::min(200, 100));
    println!("{} {}", f32::max(0.1, 0.2), f64::sqrt(2.0));
    println!("{:?} {:?}", u8::checked_add(250, 6), i128::checked_mul(1 << 100, 4));
}
