// An iterator of the program's has no end to start from unless it says so.
struct Drips(u32);

impl Iterator for Drips {
    type Item = u32;
    fn next(&mut self) -> Option<u32> {
        self.0 = self.0.checked_sub(1)?;
        Some(self.0)
    }
}

fn main() {
    let drips = Drips(3);
    let _upwards = drips.rev();
}
