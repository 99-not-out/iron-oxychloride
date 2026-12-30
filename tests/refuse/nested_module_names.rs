// What a module inside another has not got is said with the path that was
// written to come to it, all of it.

mod quay {
    pub mod crane {
        pub fn lift() -> u32 {
            2
        }
    }
}

use quay::crane;

fn by_the_whole_path() -> u32 {
    quay::crane::lower()
}

fn from_the_crate() -> u32 {
    crate::quay::crane::lower()
}

fn from_here() -> u32 {
    self::quay::crane::lower()
}

fn by_its_own_name() -> u32 {
    crane::lower()
}

fn a_type(load: quay::crane::Load) {}

fn a_value() -> u32 {
    quay::crane::REACH
}

fn main() {
    println!("{}", quay::crane::lift());
}
