// What is gone through is the variable itself, and that is the function's own.

fn total<'a>(row: &'a [u32]) -> impl Fn() -> u32 + 'a {
    || {
        let mut all = 0;
        for n in row {
            all += n;
        }
        all
    }
}

fn main() {
    println!("{}", total(&[1, 2])());
}
