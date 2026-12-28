// A `self` parameter where there is nothing for it to be: in a function that
// is in no `impl` and no trait. Each function below has one.

struct Hull {
    beam: u32,
}

fn adrift(self) -> u32 {
    1
}

fn moored(&mut self, turns: u32) -> u32 {
    turns
}

fn lent(&self) -> u32 {
    2
}

fn typed(self: &Hull) -> u32 {
    self.beam
}

fn boxed(self: Box<Hull>) -> u32 {
    3
}

fn within() -> u32 {
    fn inner(self, fathoms: u32) -> u32 {
        fathoms
    }
    4
}

fn closing() -> u32 {
    let sounding = |depth: u32| {
        fn deeper(mut self) -> u32 {
            5
        }
        depth
    };
    sounding(6)
}

mod yard {
    pub fn stacked(&self) -> u32 {
        7
    }
}

fn main() {
    println!("{}", Hull { beam: 4 }.beam + within() + closing());
}
