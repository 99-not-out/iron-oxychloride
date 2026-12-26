// The macros of the rigging loft, which the program's own file calls: and a
// call of that file's macro, which is refused here.

// Two rows of different lengths, written side by side.
macro_rules! eye_splice {
    ($($over:expr),* ; $($under:expr),*) => {
        0 $(+ $over * $under)*
    };
}

macro_rules! short_splice {
    ($strand:expr) => {
        $strand
    };
}

macro_rules! served {
    ($turns:expr) => {
        $turns
    };
}

pub fn whipped() -> i32 {
    served!(6 7)
}

// A macro that writes a call with nothing in it, of a macro that wants
// something: wherever it is called from, it is here that is pointed at.
macro_rules! parcelled {
    ($turns:expr) => {
        $turns
    };
}

macro_rules! wormed {
    () => {
        parcelled!()
    };
}
