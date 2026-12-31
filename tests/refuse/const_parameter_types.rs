// The values of a const parameter are whole numbers, characters or truths.

fn scaled<const BY: f64>(x: f64) -> f64 {
    x * BY
}

fn main() {
    println!("{}", scaled::<2.0>(1.5));
}
