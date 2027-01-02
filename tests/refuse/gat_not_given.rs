// An associated type with parameters of its own is given as many wherever it
// is named, and in an impl has as many as the trait says; and there is no
// object of a trait that has one, whichever way it is given something.

trait Crates {
    type Of<T>;
    type Label;
}

trait Packer: Crates {
    fn first(&self) -> Self::Of;
}

struct Wooden;

impl Crates for Wooden {
    type Of = Vec<u8>;
    type Label<T> = Option<T>;
}

trait Reel {
    type Frame<'a>
    where
        Self: 'a;

    fn wind(&mut self) -> Self::Frame<'_>;
}

trait Spool: Reel {
    fn length(&self) -> usize;
}

fn stacked(crates: &dyn Crates) {}

fn wound(reel: &mut dyn Reel) {}

fn measured(spool: Box<dyn Spool>) -> usize {
    spool.length()
}

fn main() {}
