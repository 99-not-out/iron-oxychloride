// `process::exit` ends the program where it stands. Nothing that a variable
// holds is dropped; what the thread had of its own by `thread_local!` is,
// and nothing that was printed is lost.

use std::process;

struct Mooring(&'static str);

impl Drop for Mooring {
    fn drop(&mut self) {
        // (the last that is printed, and it does not end its line)
        print!("the {} mooring is cast off", self.0);
    }
}

thread_local! {
    static BERTH: Mooring = Mooring("harbour");
}

fn main() {
    let _stern = Mooring("stern");
    BERTH.with(|berth| println!("made fast at the {} mooring", berth.0));
    print!("the ferry sails at once: ");
    if std::env::args().count() < 9 {
        process::exit(7);
    }
    println!("(or not at all)");
}
