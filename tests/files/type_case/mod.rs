// The type case, which gives the whole shop its spaces.

#[macro_export]
macro_rules! quad {
    () => {
        "[]"
    };
}

#[macro_export]
macro_rules! leaded {
    ($points:expr) => {
        $points + 2
    };
}

pub mod lower;

pub fn sorts() -> usize {
    crate::leaded!(24)
}
