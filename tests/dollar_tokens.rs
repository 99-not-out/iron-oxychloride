// `$` with no name and no brackets after it is a token like another: a
// pattern can end with one, a repetition can be of nothing else, and one can
// stand between the times of a repetition. A variable can be named `_`, and
// the kind of thing that it is can be written as a raw word.

macro_rules! priced {
    ($amount:literal $) => {
        $amount * 100
    };
}

macro_rules! tallied {
    ($($)*) => {
        "nothing but dollars"
    };
    ($($coin:literal)$+) => {
        0 $(+ $coin)+
    };
}

macro_rules! second_of {
    ($_:expr, $kept:expr) => {
        $kept
    };
}

macro_rules! laden {
    ($load:r#expr) => {
        $load + 1
    };
}

fn main() {
    println!("{}", priced!(4 $));
    println!("{}", tallied!($ $ $));
    println!("{}", tallied!(5 $ 10 $ 25));
    println!("{}", second_of!(unreachable!(), 7));
    println!("{}", laden!(2 * 3));
}
