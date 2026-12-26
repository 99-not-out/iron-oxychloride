// What can be wrong with the rules of a macro is of two sorts (the first is
// in macros_that_live_on.rs too). After the one rustc makes what it can of
// the macro, and what a call of it writes is there. After the other it makes
// nothing of the macro: a call of it writes nothing, and nothing is said of
// the call, whatever it is given.

// There is no such kind: so the variable is any one thing, and here it is
// given one.
macro_rules! reefed {
    ($sail:canvas) => {
        fn reef_points() -> u32 {
            $sail
        }
    };
}

reefed!(3);

fn points() -> u32 {
    reef_points() + 1
}

// One expression cannot be told from the next: nothing is made of this.
macro_rules! sheeted {
    ($main:expr $jib:expr) => {
        fn sheets() -> u32 {
            $main + $jib
        }
    };
}

sheeted!(1 2);

fn home() -> u32 {
    sheets()
}

// Nor of this, with one name for two things.
macro_rules! backed {
    ($jib:expr, $jib:expr) => {
        $jib
    };
}

fn aback() -> u32 {
    backed!(;)
}

// Nor of this, though only its second rule is wrong.
macro_rules! trimmed {
    ($sheet:literal) => {
        $sheet
    };
    luff => {
        0
    };
}

fn eased() -> u32 {
    trimmed!(4) + trimmed!(no such rule)
}

// Nor of this, which writes what is in no brackets.
macro_rules! hauled {
    ($sheet:literal) => 7;
}

fn taut() -> u32 {
    hauled!(4) + hauled!(no such rule)
}

// Nor of what rustc could read no further in: this has no `=>`.
macro_rules! belayed {
    ($sheet:literal) = {
        $sheet
    };
}

fn made_fast() -> u32 {
    belayed!(4) + belayed!(no such rule)
}

fn main() {
    println!("{}", points() + no_such_halyard);
}
