// The name of a macro and its `!` are to be followed by brackets, of one of
// the three kinds: whatever else stands there is what is pointed at.

macro_rules! warp {
    ($thread:expr) => {
        $thread
    };
}

macro_rules! weft {
    ($thread:ty) => {
        $thread
    };
}

// In what a macro wrote, wherever a call of a macro can stand: where an
// expression is,
macro_rules! picked {
    () => {
        warp! 12
    };
}

fn shed() -> u32 {
    picked!()
}

// where a statement begins,
macro_rules! beaten {
    () => {
        warp! 3;
    };
}

fn fell() {
    beaten!();
}

// where a type is,
macro_rules! lifted {
    () => {
        weft! u32
    };
}

fn heddle() {
    let raised: lifted!() = ();
}

// where a pattern is,
macro_rules! edged {
    () => {
        warp! selvedge
    };
}

fn bound() {
    let edged!() = 5;
}

// by the crate's path,
macro_rules! wound {
    () => {
        crate::warp! 6
    };
}

fn bobbin() -> u32 {
    wound!()
}

// at the end of what brackets hold,
macro_rules! thrown {
    () => {
        (warp!)
    };
}

fn shuttle() -> u32 {
    thrown!()
}

// among the items,
macro_rules! dressed {
    () => {
        warp! 7;
    };
}

dressed!();

// and in what an `impl` holds.
macro_rules! tied {
    () => {
        warp! 8;
    };
}

struct Loom;

impl Loom {
    tied!();
}

// Where what stands there is a `$name` that no pattern has, that is what is
// said of it.
macro_rules! frayed {
    () => {
        warp! $nap
    };
}

fn worn() -> u32 {
    frayed!()
}

// And what the call handed in is pointed at where it was written.
macro_rules! unpicked {
    ($($thread:tt)*) => {
        warp! $($thread)*
    };
}

fn pulled() -> u32 {
    unpicked!(9)
}

// Nor is the name of a macro followed by types, as the name of a function
// can be.
macro_rules! sized {
    () => {
        warp::<u32>!(4)
    };
}

fn sett() -> u32 {
    sized!()
}

// In the program's own text.
fn main() {
    let picks = warp! 12;
    println!("{}", picks + shed() + bobbin() + shuttle() + worn() + pulled());
}
