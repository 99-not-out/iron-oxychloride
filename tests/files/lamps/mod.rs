// The lamp room, which is declared after the flag locker: so it knows the
// locker's macros as well as the one above them both.

// (this one is its own, and is gone at the end of the file)
macro_rules! wick {
    () => {
        "a trimmed wick"
    };
}

// (and this one is the crate's)
#[macro_export]
macro_rules! trimmed {
    ($wicks:expr) => {
        $wicks * 2
    };
}

pub fn at_dusk() -> String {
    format!("{}; {}; {}", hoist!("the lamp"), dip!("blind"), wick!())
}
