// A macro that is marked #[macro_export] belongs to the crate, whichever
// file it is written in: `crate::name!` finds it from any other file, and
// from above the line that declares the module which defines it.

// (the stone is declared first, and calls what the type case exports)
mod stone;

fn proof() -> String {
    // (the ligature is two files down from here, and declared further on)
    format!("{}{}", crate::quad!(), crate::ligature!("fi"))
}

mod type_case;

fn main() {
    println!("{}", proof());
    println!("{}", stone::locked_up("ink"));
    // (in the crate's own module such a macro needs no path)
    println!("{}", leaded!(10));
    println!("{}", type_case::sorts());
    println!("{}", type_case::lower::count());
}
