// The lower case: a file of the type case's own, with one more for the crate.

#[macro_export]
macro_rules! ligature {
    ($pair:expr) => {
        concat!("<", $pair, ">")
    };
}

pub fn count() -> usize {
    crate::ligature!("ffl").len()
}
