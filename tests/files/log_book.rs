// Where a call is, when the macro that is called was written in another
// file: the place is the caller's, file and line and module.

macro_rules! entry {
    () => {
        (file!().ends_with("log_book.rs"), file!().ends_with("mod.rs"), line!(), module_path!())
    };
}

#[macro_use]
mod watch;

fn main() {
    println!("{:?}", entry!());
    println!("{:?}", watch::kept());
    println!("{:?}", relieved!());
    println!("{}", watch::below());
}
