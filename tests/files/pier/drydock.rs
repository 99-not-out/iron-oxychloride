//! Left out of every build: its own first attribute says so.
#![cfg(feature = "drydock")]

use nowhere_at_all::{Keel, Slip};

#[macro_export]
macro_rules! launch {
    () => {
        compile_error!("there is nothing to launch")
    };
}

pub fn raise(keel: Keel) -> Slip {
    keel.raise()
}
