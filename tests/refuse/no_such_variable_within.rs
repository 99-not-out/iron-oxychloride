// A `$name` that no pattern has, in what a macro wrote, is said to be no
// variable of the macro's (see no_such_variable.rs): but not where rustc
// reads with a care of its own, and says there and then what was to come.
// These are those places.

struct Forme {
    sorts: u32,
}

// The arms of a `match`.
macro_rules! proofed {
    ($page:expr) => {
        match $page {
            $galley => 1,
            _ => 2,
        }
    };
}

fn pulled() -> u32 {
    proofed!(4)
}

macro_rules! corrected {
    ($page:expr) => {
        match $page {
            4 => $stet,
            _ => 2,
        }
    };
}

fn marked_up() -> u32 {
    corrected!(4)
}

// The fields of a struct that is made, and of one that is taken apart.
macro_rules! locked_up {
    ($page:expr) => {
        Forme { sorts: $quoins }.sorts + $page
    };
}

fn imposed() -> u32 {
    locked_up!(4)
}

macro_rules! distributed {
    ($page:expr) => {
        let Forme { sorts: $case } = Forme { sorts: $page };
    };
}

fn thrown_in() {
    distributed!(4);
}

// What one of Rust's own macros is given.
macro_rules! inked {
    ($page:expr) => {
        println!("{} pages, {} pulls", $page, $pulls)
    };
}

fn rolled() {
    inked!(4);
}

macro_rules! registered {
    ($page:expr) => {
        assert!($square)
    };
}

fn squared() {
    registered!(4);
}

// The parameters of a function, and of the type of one.
macro_rules! cast {
    ($face:ident) => {
        fn $face(matrix: $mould) -> u32 {
            1
        }
    };
}

cast!(roman);

macro_rules! justified {
    ($page:expr) => {
        let spaced: fn($quads) -> u32;
    };
}

fn spaced_out() {
    justified!(4);
}

// The fields that a struct is declared with, the variants of an enum, and
// what an `impl` and a trait hold.
macro_rules! founded {
    ($face:ident) => {
        struct $face {
            body: $points,
        }
    };
}

founded!(Italic);

macro_rules! sized {
    ($face:ident) => {
        enum $face {
            $pica,
        }
    };
}

sized!(Bodies);

macro_rules! dressed {
    ($face:ident) => {
        impl $face {
            fn $plane() {}
        }
    };
}

dressed!(Forme);

macro_rules! bound {
    ($face:ident) => {
        trait $face {
            fn $sewn();
        }
    };
}

bound!(Quire);

// And then the places that look like those, and are not: where there is no
// such variable, as anywhere else.
macro_rules! folded {
    ($page:expr) => {
        $page.max($sheet)
    };
}

fn gathered() -> u32 {
    folded!(4)
}

macro_rules! collated {
    ($page:expr) => {
        [1, 2, 3][$signature]
    };
}

fn in_order() -> u32 {
    collated!(4)
}

macro_rules! trimmed {
    ($page:expr) => {
        let ($head, tail) = ($page, 2);
    };
}

fn cut() {
    trimmed!(4);
}

macro_rules! stamped {
    ($face:ident) => {
        struct $face(u32, $foil);
    };
}

stamped!(Spine);

macro_rules! shelved {
    ($room:ident) => {
        mod $room {
            fn $press() {}
        }
    };
}

shelved!(stacks);

macro_rules! tooled {
    ($page:expr) => {
        |gilt: u32, $leaf| gilt + $page
    };
}

fn finished() -> u32 {
    let tool = tooled!(4);
    tool(1, 2)
}

// (What a `Fn` takes is read as the rest of a type is: unlike what a `fn`
// takes, above.)
macro_rules! justified {
    ($page:expr) => {
        let _spaced: &dyn Fn($quad) -> u32;
    };
}

fn set_flush() {
    justified!(4);
}

fn main() {
    println!("{}", pulled());
}
