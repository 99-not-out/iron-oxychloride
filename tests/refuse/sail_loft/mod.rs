// The sail loft's macro, which the whole crate may call: and which is
// defined as no macro may be.

#[macro_export]
macro_rules! reef {
    ($points:expr $bands:expr) => {
        $points * $bands
    };
    ($points:expr) => {
        $points
    };
}

pub fn furled() -> u32 {
    reef!(3)
}
