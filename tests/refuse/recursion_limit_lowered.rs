// The crate may say how deep a macro is to call itself, and less is as good
// as more: here eight calls are as deep as it goes, and the ninth is refused.

#![recursion_limit = "8"]

macro_rules! fathoms {
    () => {
        0u32
    };
    ($mark:tt $($rest:tt)*) => {
        1u32 + fathoms!($($rest)*)
    };
}

fn main() {
    let shoal = fathoms!(| | | | | | |);
    let deep = fathoms!(| | | | | | | |);
    std::process::exit((shoal + deep) as i32);
}
