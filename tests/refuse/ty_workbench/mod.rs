// (tests/refuse/ty_infinite_size_across_files.rs is the program that this is a module of)

pub fn count() -> u8 {
    2
}

pub struct Panel {
    pub frame: Option<super::Frame>,
}

pub struct Hinge {
    pin: Hinge,
}
