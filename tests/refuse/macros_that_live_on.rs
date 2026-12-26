// What can be wrong with the rules of a macro is of two sorts (the other is
// in made_of_a_wrong_macro.rs). After this sort rustc makes what it can of
// the macro, and a call of it is looked at as a call of that.

// There is no such kind: so the variable is any one thing.
macro_rules! doused {
    ($sail:canvas) => {
        $sail
    };
}

fn too_much() -> u32 {
    doused!(2 + 3)
}

fn too_little() -> u32 {
    doused!()
}

// No kind at all: the same.
macro_rules! brailed {
    ($sail) => {
        $sail
    };
}

fn brailed_up() -> u32 {
    brailed!(4) + brailed!(4 4)
}

// A colon and nothing after it, or brackets where the kind was to be: the
// same again, and nothing is made of the brackets.
macro_rules! furled {
    ($sail:) => {
        $sail
    };
}

fn furled_tight() -> u32 {
    furled!(6)
}

macro_rules! stowed {
    ($sail:(gasket)) => {
        $sail
    };
}

fn stowed_away() -> u32 {
    stowed!(8)
}

// Neither `*`, `+` nor `?`: it is as if `*` were there, and nothing between
// the times, in the pattern and in what is written.
macro_rules! set_all {
    ($($sail:literal)) => {
        0 $(+ $sail)
    };
}

fn all_set() -> u32 {
    set_all!(1 2 3)
}

fn none_set() -> u32 {
    set_all!(1, 2)
}

// Brackets where one of the three was to be: the same, and nothing is made
// of the brackets.
macro_rules! bent_on {
    ($($sail:literal) (hank)) => {
        0 $(+ $sail)*
    };
}

fn bent() -> u32 {
    bent_on!(1 2)
}

fn hanked() -> u32 {
    bent_on!(1 (hank))
}

// `?` with something between the times: it is as if `*` were there as well,
// and nothing between the times.
macro_rules! shaken_out {
    ($($reef:literal),?) => {
        0 $(+ $reef)*
    };
}

fn shaken() -> u32 {
    shaken_out!(1 2) + shaken_out!() + shaken_out!(1,)
}

// `$$`: one `$` is to be there.
macro_rules! paid_off {
    ($$ $wage:literal) => {
        $wage
    };
}

fn paid() -> u32 {
    paid_off!($ 9)
}

fn unpaid() -> u32 {
    paid_off!(9)
}

// What is written is wrong: it is written all the same, as far as that goes.
macro_rules! hove_to {
    ($hours:literal) => {
        $hours $(+ 1)
    };
}

fn hove() -> u32 {
    hove_to!(2)
}

macro_rules! logged {
    ($knots:literal) => {
        $knots + $7
    };
}

fn log() -> u32 {
    logged!(5)
}

// (A `$` and a name of rustc's own is what such a `$7` is written as: two
// things, to a macro that is handed them.)
macro_rules! sounded {
    ($lead:tt $line:tt) => {
        0
    };
}

macro_rules! cast {
    () => {
        sounded!($7)
    };
}

fn swung() -> u32 {
    cast!()
}

fn main() {
    println!("{}", all_set() + paid());
}
