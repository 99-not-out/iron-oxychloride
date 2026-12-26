// Three things end the reading of a macro's rules: a pattern that is in no
// brackets, once its rule has been read; a pattern with no `=>` after it; a
// rule with no `;` after it. What is wrong further on is not said.

// A pattern in no brackets. What its rule writes is still looked at, and the
// rule after it is not.
macro_rules! sounded {
    fathoms => 6;
    ($depth:lead) => {
        0
    };
}

// (where it is the second rule, the first has been looked at)
macro_rules! charted {
    ($depth:lead) => {
        0
    };
    shoal => {
        1
    };
    ($depth:line) => {
        2
    };
}

// (and nothing is asked to come after its rule)
macro_rules! swept {
    wreck => {
        0
    }
    (clear) => {
        1
    };
}

// No `=>` after a pattern.
macro_rules! buoyed {
    ($mark:can) [red] => {
        0
    };
    ($mark:cone) => {
        1
    };
}

// (what is wrong with the pattern itself has been said by then)
macro_rules! beaconed {
    ($mark:expr $lamp:expr) lit => {
        0
    };
}

// (but not that two of its variables have one name: that is found when a
// rule is all there, with what it writes. So it is said of a rule that
// comes before the one that is cut short, and not of that one)
macro_rules! moored {
    ($ring:tt $ring:tt) => {
        0
    };
    ($chain:tt $chain:tt) -> {
        1
    };
}

macro_rules! slipped {
    ($chain:tt $chain:tt)
}

macro_rules! weighed {
    ($chain:tt $chain:tt) =>
}

// (and what a rule writes need not be in brackets, for the rule to be all
// there)
macro_rules! hauled {
    ($chain:tt $chain:tt) => 2;
}

// No `;` between two rules.
macro_rules! lit {
    ($lamp:wick) => {
        0
    }
    ($lamp:mantle) => {
        1
    };
}

// The rules end where `=>` was to come.
macro_rules! dredged {
    ($silt:expr) => {
        $silt
    };
    ($silt:expr, $spoil:expr)
}

// They end where what a rule writes was to come.
macro_rules! piled {
    ($post:expr) =>
}

// And a `;` too many is a pattern in no brackets, with no `=>` after it.
macro_rules! shored {
    ($bank:expr) => {
        $bank
    };;
}

fn main() {
    println!("{}", 0);
}
