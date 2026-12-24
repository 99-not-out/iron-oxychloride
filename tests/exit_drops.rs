// process::exit leaves at once: nothing is dropped on the way.

use std::process;

struct Signal(&'static str);

impl Drop for Signal {
    fn drop(&mut self) {
        println!("  {} hauled down", self.0);
    }
}

fn leave(code: i32) -> ! {
    let _local = Signal("the one in the function");
    println!("  leaving with {}", code);
    process::exit(code)
}

fn main() {
    let _kept = Signal("the one in main");
    {
        let _gone = Signal("the one in a block");
    }
    if std::env::args().count() > 0 {
        leave(3);
    }
    println!("  never printed");
}
