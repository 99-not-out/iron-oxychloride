// Macros, in a program of several files. A macro is known from the line it
// is defined on to the end of the module that it is defined in: so a module
// that is declared below it knows it, wherever the module's file is. A
// module that is marked #[macro_use] leaves its own macros to what comes
// after it; and one that is marked #[macro_export] is the crate's, to be
// called as `crate::name!` from anywhere.

macro_rules! hoist {
    ($flag:expr) => {
        format!("hoist {}", $flag)
    };
}

#[macro_use]
mod flags;

mod lamps;

mod tower {
    // (a module that is written out here may have one in a file: tower/bells.rs)
    #[macro_use]
    pub mod bells;

    pub fn noon() -> String {
        strike!(8)
    }
}

fn main() {
    println!("{}", hoist!("the blue peter"));
    println!("{}", flags::answering());
    println!("{}", dip!("ensign"));
    println!("{:?}", code![1, 2, 3]);
    println!("{}", lamps::at_dusk());
    println!("{}", crate::trimmed!(4));
    println!("{}", tower::noon());
    println!("{}", tower::bells::watch());
}
