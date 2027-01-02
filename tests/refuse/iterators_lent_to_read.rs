// What is nothing to go through is refused; and a `&` to an iterator is not,
// where a `&mut` to one is.
struct Countdown(u32);

impl Iterator for Countdown {
    type Item = u32;
    fn next(&mut self) -> Option<u32> {
        self.0 = self.0.checked_sub(1)?;
        Some(self.0)
    }
}

fn sum_of<I: IntoIterator<Item = u32>>(from: I) -> u32 {
    from.into_iter().sum()
}

fn lent(down: &Countdown) -> u32 {
    sum_of(down)
}

fn number(n: u32) {
    for _ in n {}
}

fn text(text: &str) {
    for _ in text {}
}

fn main() {
    let mut down = Countdown(3);
    sum_of(&mut down);
    lent(&down);
    number(3);
    text("abc");
}
