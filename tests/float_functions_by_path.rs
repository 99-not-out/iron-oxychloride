// A function of a float called by its path goes past what a float holds as
// the method does: to infinity, or to what is no number.
fn big(x: f64) -> f64 {
    f64::powi(x, 400)
}
fn exp(x: f64) -> f64 {
    f64::exp(x)
}
fn root(x: f64) -> f64 {
    f64::sqrt(x)
}
fn narrow(x: f64) -> f64 {
    f64::recip(x)
}
fn total(xs: &[f64]) -> f64 {
    Iterator::sum::<f64>(xs.iter())
}
fn add(a: f64, b: f64) -> f64 {
    std::ops::Mul::mul(a, b)
}
fn each(xs: [f64; 2]) -> [f64; 2] {
    xs.map(f64::exp)
}
fn main() {
    println!(
        "{} {} {} {} {} {} {:?}",
        big(1e10),
        exp(1e5),
        root(-1.0),
        narrow(0.0),
        total(&[1e308, 1e308]),
        add(1e300, 1e300),
        each([1e9, 0.0])
    );
}
