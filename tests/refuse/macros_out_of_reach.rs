// Where a macro is known is a matter of lines, across files as within one:
// the file of a module is read where the module is declared.

mod out_of_reach;

macro_rules! too_late {
    () => {
        1
    };
}

fn main() {
    println!("{}", out_of_reach::early() + too_late!());
    // (the module is not marked #[macro_use], so its macro stayed in its file)
    println!("{}", kept_in!());
}
