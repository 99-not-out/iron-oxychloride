// Calls that no rule of the macro has a place for.

macro_rules! moor {
    ($boat:ident at $berth:expr) => {
        ($berth, stringify!($boat))
    };
    ($boat:ident) => {
        (0, stringify!($boat))
    };
}

macro_rules! cast_off {
    ($first:ident $(, $rest:ident)*) => {
        1 $(+ { let $rest = 1; $rest })*
    };
}

// Two names in a row, and nothing to say which the first one is.
macro_rules! tow {
    ($($tug:ident)* $barge:ident) => {
        0
    };
}

// A comma after a tug, and nothing to say whether another tug comes next or
// the pilot does: the two that it may be are named in the order that the
// pattern has them.
macro_rules! convoy {
    ($($tug:ident),* , $pilot:ident) => {
        0
    };
}

// A pattern that can be read in two ways up to the same name, with a
// repetition of nothing taken or passed by: the name is one of the things
// that the token may be, and is said once. So is a token of the pattern's
// own that both ways come to, which is one other option.
macro_rules! berthed {
    ($($() ; +)? $($lighter:ident)? $ferry:tt) => {
        0
    };
}

macro_rules! warped {
    ($($() ; +)? $($hawser:tt)? fast) => {
        0
    };
}

macro_rules! buoyed {
    ($($() ; +)? $buoy:tt) => {
        0
    };
}

// A macro that never stops calling itself.
macro_rules! drift {
    ($far:expr) => {
        drift!($far + 1)
    };
}

mod yard {
    macro_rules! careen {
        () => {
            "hauled out"
        };
    }

    pub fn dry() -> &'static str {
        careen!()
    }
}

fn a_token_too_many() -> (i32, &'static str) {
    moor!(skiff at 4, 5)
}

fn the_wrong_word() -> (i32, &'static str) {
    moor!(skiff on 4)
}

fn stopped_short() -> (i32, &'static str) {
    moor!(skiff at)
}

fn nothing_given() -> i32 {
    cast_off!()
}

fn no_such_macro() -> i32 {
    haul_in!(3)
}

fn not_defined_yet() -> i32 {
    weigh_anchor!()
}

macro_rules! weigh_anchor {
    () => {
        7
    };
}

fn left_in_the_yard() -> &'static str {
    careen!()
}

fn which_is_the_barge() -> i32 {
    tow!(one two three)
}

fn who_leads() -> i32 {
    convoy!(one, two)
}

fn which_is_the_ferry() -> i32 {
    berthed!(quay)
}

fn made_fast() -> i32 {
    warped!(fast)
}

fn on_station() -> i32 {
    buoyed!(bell)
}

fn never_arrives() -> i32 {
    drift!(0)
}

macro_rules! sounded {
    ($depth:expr) => {
        $depth
    };
}

macro_rules! hailed {
    ($ship:expr, $port:expr) => {
        $ship
    };
}

// What a call is given ends just after the last of it.
fn half_a_sum() -> i32 {
    sounded!(6 *   )
}

fn one_short() -> i32 {
    hailed!(3,    )
}

fn nothing_in_the_middle() -> i32 {
    hailed!(1 +, 2)
}

// A macro may refuse the program in words of its own.
macro_rules! in_harbour {
    (sail) => {
        compile_error!("no sailing in the harbour")
    };
    (row) => {
        2
    };
}

fn under_way() -> i32 {
    in_harbour!(row) + in_harbour!(sail)
}

compile_error!("the tide is out");

fn main() {
    println!("{:?} {:?} {:?}", a_token_too_many(), the_wrong_word(), stopped_short());
    println!("{} {} {}", nothing_given(), no_such_macro(), not_defined_yet());
    println!("{} {} {}", left_in_the_yard(), which_is_the_barge(), never_arrives());
    println!("{} {}", half_a_sum(), one_short());
    println!("{} {} {}", nothing_in_the_middle(), under_way(), yard::dry());
}
