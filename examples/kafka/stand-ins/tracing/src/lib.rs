//! A stand-in for the crate `tracing`: what is said to it goes nowhere, as
//! it does with the crate itself where no program asked to hear it.

#[macro_export]
macro_rules! trace {
    ($($said:tt)*) => {
        if false {
            let _ = format!($($said)*);
        }
    };
}

#[macro_export]
macro_rules! debug {
    ($($said:tt)*) => {
        $crate::trace!($($said)*)
    };
}

#[macro_export]
macro_rules! warn {
    ($($said:tt)*) => {
        $crate::trace!($($said)*)
    };
}
