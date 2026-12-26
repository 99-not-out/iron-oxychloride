// compile_error! among the items of a module: of a name that nothing can be
// found for in what is written in that module, nothing is said. In the
// modules inside it, and outside it, what a name means is known, and a name
// that nothing can be found for is said to be that.
//
// compile_error! anywhere else is one thing that is wrong among the others,
// and leaves no name in doubt: in a function, as a statement or in an
// expression; in what a constant is; among the functions of an `impl`.

mod quay {
    compile_error!("the quay is closed");

    pub fn berths() -> u32 {
        bollards * 2
    }

    pub mod crane {
        pub fn lifts() -> u32 {
            hooks + 1
        }
    }
}

mod slip {
    pub fn keels() -> u32 {
        compile_error!("and nobody has counted the keels");
        blocks
    }
}

struct Dock;

impl Dock {
    compile_error!("the dock gates are not listed");
}

const DRAUGHT: u32 = compile_error!("the draught is not marked");

fn main() {
    let tide = ebb;
    let lights: u32 = compile_error!("the lights are out");
    println!("{} {} {}", tide, lights, quay::berths() + quay::crane::lifts() + slip::keels());
}
