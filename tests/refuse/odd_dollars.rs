// What may come after a `$` in a pattern: a name and its kind, or brackets.
// Other things are refused, each in its own words.

// Not a name. (What rustc makes of it is a variable of a name of its own,
// and two of them are one name for two things.)
macro_rules! stowed {
    ($7) => {
        0
    };
    ($"cask", $'hold) => {
        0
    };
}

// Another `$`.
macro_rules! lashed {
    ($$ $cask:expr, $cask:expr) => {
        0
    };
}

// Brackets that are not round ones: a repetition all the same.
macro_rules! chocked {
    ($[$cask:expr] * $cask:expr) => {
        0
    };
    (${$cask:ident}) => {
        0
    };
}

// The kind is to be one word. Where it is a token that is not, that token
// is pointed at, and nothing is made of it; where it is brackets, or nothing
// at all, the variable is. (Such a token is what is pointed at for the
// variable from then on, too: as it is here for coming after a type.)
macro_rules! slung {
    ($cask:9 $cask:expr) => {
        0
    };
    ($cask:[$cask:expr]) => {
        0
    };
    ($cask: ) => {
        0
    };
    ($cask: $tier:expr, $tier:expr) => {
        0
    };
    ($tier:ty $cask:"oak") => {
        0
    };
}

// A kind that is a keyword is shown as the raw word that it would have to be.
macro_rules! broached {
    ($cask:fn) => {
        0
    };
    ($cask:true) => {
        0
    };
    ($cask:crate) => {
        0
    };
    ($cask:r#barrel) => {
        0
    };
}

// And in what a rule writes, `$` and then what is no word.
macro_rules! tapped {
    ($cask:expr) => {
        $cask + $3 + $, + $"bung"
    };
}

fn main() {
    println!("{}", 0);
}
