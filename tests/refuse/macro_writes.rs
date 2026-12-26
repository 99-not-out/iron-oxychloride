// What a macro writes that cannot be read.

// Two rows of different lengths, written side by side.
macro_rules! lash {
    ($($spar:ident),* ; $($knot:expr),*) => {
        [$(($spar, $knot)),*]
    };
}

// Two rows of different lengths again, and one of them written before the
// two are written together: it is the two that are together that are named.
macro_rules! reeve {
    ($($block:ident),* ; $($line:expr),*) => {
        [$(($block, [$($line + $block),*])),*]
    };
}

// A row that is written as if it were one thing.
macro_rules! coil {
    ($($turn:expr),*) => {
        $turn
    };
}

// Something that is repeated, with nothing in it that was.
macro_rules! splice {
    ($strand:expr) => {
        [$($strand),*]
    };
}

// More than the one expression that there is room for.
macro_rules! two_bells {
    () => {
        1 2
    };
}

// Half an expression.
macro_rules! half_hitch {
    ($rope:expr) => {
        $rope +
    };
}

macro_rules! whipped {
    ($end:expr) => {
        $end
    };
}

// An expression that ends with a `;` where no statement is wanted.
macro_rules! belayed {
    ($pin:expr) => {
        $pin * 2;
    };
}

// Something that is to be written at least once, and nothing to write it
// for.
macro_rules! seized {
    ($($turn:expr),*) => {
        0 $(+ $turn)+
    };
}

// A word of the caller's that cannot stand where the macro puts it: it is
// the macro's `$name` that is pointed at, where the word came to be.
macro_rules! bent_on {
    ($sail:ident) => {
        $sail
    };
}

fn uneven() -> [(i32, i32); 2] {
    let (fore, main) = (1, 2);
    lash!(fore, main; 3)
}

fn threaded() -> [(i32, [i32; 3]); 2] {
    let (upper, lower) = (1, 2);
    reeve!(upper, lower; 3, 4, 5)
}

fn all_at_once() -> i32 {
    coil!(1, 2, 3)
}

fn nothing_to_repeat() -> [i32; 1] {
    splice!(4)
}

fn too_much() -> i32 {
    two_bells!()
}

fn too_little() -> i32 {
    half_hitch!(5)
}

fn cut_short() -> i32 {
    whipped!(6 *)
}

fn made_fast() -> i32 {
    let pins = belayed!(3);
    pins
}

fn no_turns() -> i32 {
    seized!()
}

fn no_sail() -> i32 {
    bent_on!(fn)
}

fn main() {
    println!("{} {}", no_turns(), no_sail());
    println!("{:?} {} {:?}", uneven(), all_at_once(), nothing_to_repeat());
    println!("{} {} {} {}", too_much(), too_little(), cut_short(), made_fast());
}
