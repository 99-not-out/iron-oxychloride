// A path that begins with `::` starts outside the program. A module of the
// program's own is not there: such a path names nothing, wherever it is
// written.

mod helper {
    pub struct Tool;

    pub struct Bit {
        pub size: u8,
    }

    pub const COUNT: u8 = 2;

    pub fn turn() -> u8 {
        1
    }
}

use ::helper::Tool as Spanner;

fn count() -> u8 {
    3
}

// called
fn turned() -> u8 {
    ::helper::turn()
}

// as a type
fn tool() -> u8 {
    let tool: ::helper::Tool = helper::Tool;
    let _ = tool;
    0
}

// in a pattern
fn counted(n: u8) -> bool {
    match n {
        ::helper::COUNT => true,
        _ => false,
    }
}

// as the struct that is made
fn bit() -> u8 {
    let bit = ::helper::Bit { size: 4 };
    bit.size
}

// and one name alone
fn recount() -> u8 {
    ::count()
}

fn main() {
    let _ = (turned(), tool(), counted(2), bit(), recount(), count(), Spanner);
    let _ = (helper::turn(), helper::COUNT, helper::Bit { size: 1 }.size);
}
