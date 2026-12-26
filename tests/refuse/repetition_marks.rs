// `$( ... )` is to be followed by `*`, `+` or `?`, with at most one token
// before that to stand between the times. Where it is not, that is said: of
// the brackets, if nothing follows them, and of what is in the way if
// something does. The reading goes on as if `*` had been there, with nothing
// between the times, after whatever was in the way.

// Nothing follows the brackets.
macro_rules! hoisted {
    ($($flag:ident)) => {
        0
    };
}

// One token follows, and that is all.
macro_rules! dipped {
    ($($flag:ident) over) => {
        0
    };
}

// Two follow, and the second is none of the three. (Nothing is made of
// either. What comes after them is read as it would have been: and there the
// name of what is repeated is given to two things more.)
macro_rules! struck {
    ($($flag:ident) over all $flag:ident $flag:ident) => {
        0
    };
}

// Brackets cannot stand between the times, and nothing is made of them or of
// what is in them.
macro_rules! bent_on {
    ($($flag:ident) [$flag:ident] * $flag:ident) => {
        0
    };
}

// It is as if `*` had been there: a repetition of that any number of times
// may be of nothing, without end.
macro_rules! flown {
    ($($($flag:ident))*) => {
        0
    };
}

// And nothing stands between the times, whatever was written there: `over`
// is not said to follow the expression. What does follow it is what is left
// when the two tokens that were in the way are gone.
macro_rules! dressed {
    ($($flag:expr) over) => {
        0
    };
    ($($flag:expr) , aloft $mast:expr) => {
        0
    };
}

// The same of what a rule writes.
macro_rules! signalled {
    ($($flag:ident),*) => {
        [$($flag)]
    };
    ($($flag:ident);*) => {
        [$($flag) ,]
    };
    ($($flag:ident)*) => {
        [$($flag) , ;]
    };
    ($flag:ident) => {
        [$($flag) (,) *]
    };
}

fn main() {
    println!("{}", 0);
}
