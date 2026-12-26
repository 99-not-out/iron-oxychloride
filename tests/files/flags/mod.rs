// The flag locker. The file that declares this module marks it #[macro_use],
// so these two are known there from that line on.

macro_rules! dip {
    ($flag:expr) => {
        format!("dip the {}", $flag)
    };
}

macro_rules! code {
    ($($number:expr),*) => {
        [$($number * 10),*]
    };
}

pub fn answering() -> String {
    // (a macro of the file that declares this module, from above the declaration)
    hoist!("the answering pennant")
}
