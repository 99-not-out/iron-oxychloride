// (tests/refuse/in_another_file.rs is the program that this is a module of)

pub struct Rope {
    fathoms: u32,
}

impl Rope {
    pub fn new(fathoms: u32) -> Rope {
        Rope { fathoms }
    }

    pub fn spliced(&self) -> u32 {
        self.fathoms + slack
    }
}

fn tar() -> u32 {
    pitch + 1
}
