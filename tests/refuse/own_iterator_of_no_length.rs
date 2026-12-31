// Nor does one say how long it is, unless it is an ExactSizeIterator.
struct Drips(u32);

impl Iterator for Drips {
    type Item = u32;
    fn next(&mut self) -> Option<u32> {
        self.0 = self.0.checked_sub(1)?;
        Some(self.0)
    }
}

fn main() {
    println!("{}", Drips(3).len());
}
