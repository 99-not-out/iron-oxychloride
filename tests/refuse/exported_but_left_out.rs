// A macro that a #[cfg] leaves out is not the crate's, whatever stands on it.

fn above() -> i32 {
    crate::lead_line!()
}

#[cfg(any())]
#[macro_export]
macro_rules! lead_line {
    () => {
        7
    };
}

#[cfg(any())]
mod trials {
    #[macro_export]
    macro_rules! soundings {
        () => {
            3
        };
    }
}

#[cfg_attr(any(), macro_export)]
macro_rules! fathoms {
    () => {
        2
    };
}

fn main() {
    println!("{} {} {}", above(), crate::soundings!(), crate::fathoms!());
}
