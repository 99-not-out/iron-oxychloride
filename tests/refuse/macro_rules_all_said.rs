// All that is wrong with the rules of a macro is said, and not the first of
// it alone: of each rule, and of each part of a pattern.

// Three rules, and something wrong with the pattern of each.
macro_rules! berthed {
    ($ship:vessel) => {
        1
    };
    ($ship) => {
        2
    };
    ($ship:expr $quay:expr) => {
        3
    };
}

// Two things wrong in one pattern. And a variable of no kind that there is,
// or of none at all, is taken for any one thing: a `tt`, which may not come
// after an expression or a type.
macro_rules! moored {
    ($bow:hawser, $stern:warp) => {
        0
    };
    ($bow:expr $stern) => {
        0
    };
    ($bow:ty $stern:spring) => {
        0
    };
}

// One name for two things, though the first of them is of no kind.
macro_rules! fendered {
    ($side, $side:expr) => {
        0
    };
}

// What two rules write is in no brackets. Each is told so, and the pattern
// of the third is still looked at.
macro_rules! warped {
    () => 0;
    (astern) => 1;
    ($tug:expr $line:expr) => {
        2
    };
}

// What is wrong with what a rule writes, and then with the rule after it.
macro_rules! slipped {
    ($($line:expr),*) => {
        [$($line)]
    };
    ($line:cable) => {
        0
    };
}

// A pattern that nothing is made of the macro after: what its rule writes is
// read all the same, and what is wrong with that is said as well.
macro_rules! doubled_up {
    ($bow:expr $stern:expr) => {
        [$($bow) $9]
    };
}

// A variable with no kind, and no colon either: what comes next in the
// pattern is what stands straight after its name.
macro_rules! sprung {
    ($line $bow:expr $stern:expr) => {
        0
    };
}

// `?` takes nothing between its times. Nothing is taken to be there, then:
// so what follows the repetition is what follows the expression.
macro_rules! cast_off {
    ($($line:expr),? ashore) => {
        0
    };
}

// A pattern that is wrong, and no rule after `=>`.
macro_rules! singled_up {
    ($line:rope) =>
}

fn main() {
    println!("{}", 0);
}
