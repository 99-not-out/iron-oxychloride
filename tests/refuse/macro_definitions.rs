// Macros that are wrong before anyone calls them.

// An expression may be followed by `=>`, `,` or `;`: not by another.
macro_rules! two_sails {
    ($main:expr $jib:expr) => {
        $main + $jib
    };
}

// There is no such kind of thing.
macro_rules! reefed {
    ($sail:canvas) => {
        $sail
    };
}

// What kind of thing is it to be?
macro_rules! furled {
    ($sail) => {
        $sail
    };
}

// One name for two things.
macro_rules! trimmed {
    ($sheet:expr, $sheet:expr) => {
        $sheet
    };
}

// Nothing, any number of times.
macro_rules! becalmed {
    ($()*) => {
        0
    };
}

// What a rule writes is to be in brackets.
macro_rules! luffed {
    () => 0;
}

// `=>` is what stands between the two halves of a rule.
macro_rules! gybed {
    () -> { 0 };
}

// No rules at all.
macro_rules! adrift {}

// A type may be followed by `=>`, `,`, `=`, `|`, `;`, `:`, `>`, `>>`, `[`, `{`, `as`, `where`: not by `+`.
macro_rules! rigged {
    ($mast:ty + $boom:ty) => {
        0
    };
}

// `?` takes nothing between its times: there is one time at most.
macro_rules! tacked {
    ($($leg:expr),?) => {
        0
    };
}

fn main() {
    println!("{}", 0);
}
