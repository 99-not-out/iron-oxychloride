// A function of an impl is `unsafe` to call where the trait says it is, and
// only there: a caller that knows the trait alone has to know which.

trait Valve {
    fn open(&mut self) -> bool;
    fn shut(&mut self);
}

struct Tap {
    turns: u32,
}

impl Valve for Tap {
    unsafe fn open(&mut self) -> bool {
        self.turns += 1;
        self.turns > 3
    }

    fn shut(&mut self) {
        self.turns = 0;
    }
}

fn main() {
    let mut tap = Tap { turns: 0 };
    tap.shut();
}
