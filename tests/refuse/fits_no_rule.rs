// Calls that fit no rule of their macro, or fit one in two ways: how often
// what is repeated may come, and which rule says why when none has a place
// for the call.

// At least one knot.
macro_rules! bent {
    ($($knot:expr),+) => {
        0 $(+ $knot)+
    };
}

// One ensign, or none.
macro_rules! worn {
    ($($ensign:ident)?) => {
        0 $(+ stringify!($ensign).len())?
    };
}

// Of the rules that have no place for a call, the one that got furthest
// into it says why: here the second, whichever the call is nearest to.
macro_rules! signal {
    (one $flag:ident) => {
        1
    };
    (two long short $count:literal) => {
        2
    };
    (two long) => {
        3
    };
}

// A flag that either hoist could be flying.
macro_rules! dressed {
    ($(flag)* $(flag)*) => {
        0
    };
}

// A call with nothing in it, which a macro wrote, of a macro that wants
// something: it is the macro that wrote it that is pointed at.
macro_rules! paid_out {
    ($cable:expr) => {
        $cable
    };
}

macro_rules! veered {
    () => {
        paid_out!()
    };
}

fn none_bent() -> i32 {
    bent!()
}

fn two_worn() -> usize {
    worn!(red blue)
}

fn misread() -> i32 {
    signal!(two long short oops)
}

fn cut_short() -> i32 {
    signal!(two long short)
}

fn overall() -> i32 {
    dressed!() + dressed!(flag)
}

fn all_out() -> i32 {
    veered!()
}

fn main() {
    println!("{} {} {}", none_bent(), two_worn(), misread());
    println!("{} {} {}", cut_short(), overall(), all_out());
}
