// What is wrong in what a macro writes is wrong once for each call of the
// macro, and is said for each: where in the macro it is, and which call it
// was that came to it.

// A variable that the pattern does not have.
macro_rules! poured {
    ($metal:expr) => {
        $metal + $dross
    };
}

fn first_heat() -> u32 {
    poured!(3)
}

fn second_heat() -> u32 {
    poured!(5)
}

// And twice in one function.
fn both_heats() -> u32 {
    poured!(1) + poured!(2)
}

// A name that nothing has where the macro was written.
macro_rules! drawn {
    ($bar:expr) => {
        $bar * anvil_weight
    };
}

fn drawn_out() -> u32 {
    drawn!(2)
}

fn drawn_thin() -> u32 {
    drawn!(3)
}

// A function that there is none of.
macro_rules! tempered {
    ($blade:expr) => {
        quench($blade)
    };
}

fn struck() -> u32 {
    tempered!(9)
}

fn struck_again() -> u32 {
    tempered!(7)
}

// A call that another macro wrote: which is said too.
macro_rules! forged {
    ($bar:expr) => {
        tempered!($bar)
    };
}

fn welded() -> u32 {
    forged!(4)
}

// Where a `$name` stands, when what the call gave for it will not do there.
macro_rules! stamped {
    ($mark:ident) => {
        struct $mark;
    };
}

mod patterns {
    stamped!(fn);
}

mod castings {
    stamped!(fn);
}

// But what is wrong as the macro writes is said of the macro, and once,
// though two calls come to it.
macro_rules! riveted {
    ($($plate:expr),*) => {
        0 + $plate
    };
}

fn seam() -> u32 {
    riveted!(1, 2)
}

fn other_seam() -> u32 {
    riveted!(3)
}

macro_rules! bolted {
    ($($nut:expr),*) => {
        0 $(+ 1)*
    };
}

fn flange() -> u32 {
    bolted!(1)
}

fn other_flange() -> u32 {
    bolted!(2, 3)
}

macro_rules! brazed {
    ($($joint:expr),*) => {
        0 $(+ $joint)+
    };
}

fn lap() -> u32 {
    brazed!()
}

fn other_lap() -> u32 {
    brazed!()
}

// A macro that calls itself may be a long way in when it goes wrong.
macro_rules! hammered {
    () => {
        $anvil
    };
    ($blow:tt $($more:tt)*) => {
        hammered!($($more)*)
    };
}

fn blows() -> u32 {
    hammered!(one two three four)
}

// (the calls it makes of itself are all at one place, which is shown once)
fn two_blows() -> u32 {
    hammered!(one two)
}

fn three_blows() -> u32 {
    hammered!(one two three)
}

// Three macros in, where each call is at a place of its own, each is shown.
macro_rules! planished {
    ($sheet:expr) => {
        forged!($sheet)
    };
}

fn raised() -> u32 {
    planished!(5)
}

// One macro more, and they are the first and the last of the calls.
macro_rules! burnished {
    ($sheet:expr) => {
        planished!($sheet)
    };
}

fn polished() -> u32 {
    burnished!(6)
}

// What is found out of reach in what a macro wrote.
mod stores {
    fn locked() -> u32 {
        3
    }
}

macro_rules! drawn_from_stores {
    () => {
        stores::locked()
    };
}

fn issued() -> u32 {
    drawn_from_stores!()
}

fn issued_again() -> u32 {
    drawn_from_stores!()
}

fn main() {
    println!("{}", first_heat());
}
