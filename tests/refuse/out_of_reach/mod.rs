// The file that declares this module defines `too_late!` after it does so.

macro_rules! kept_in {
    () => {
        2
    };
}

pub fn early() -> i32 {
    too_late!() + kept_in!()
}
