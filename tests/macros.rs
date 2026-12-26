// macro_rules!: a call is matched against the rules of its macro, the first
// rule that fits writes the code, and that code stands where the call stood.

// no arguments, and one rule
macro_rules! tick {
    () => {
        println!("tick")
    };
}

// an expression is taken whole: `2 + 3` is doubled, not just its `3`
macro_rules! doubled {
    ($amount:expr) => {
        $amount * 2
    };
}

// rules are tried in order, and words in a rule stand for themselves
macro_rules! wind {
    (fully) => {
        "wound to the stop"
    };
    (by $turns:expr) => {
        format!("wound {} turns", $turns)
    };
    ($from:expr => $to:expr) => {
        format!("wound from {} to {}", $from, $to)
    };
}

// a macro may write items: here a function for each name it is given
macro_rules! wheel {
    ($name:ident, $teeth:expr) => {
        fn $name() -> u32 {
            $teeth
        }
    };
}

wheel!(centre, 64);
wheel!(third, 60);
wheel!(escape, 15);

// any number of arguments, and a comma that may trail
macro_rules! train {
    ($($wheel:ident),* $(,)?) => {
        [$($wheel()),*]
    };
}

// one or more: the rule calls the macro again with what is left
macro_rules! slowest {
    ($only:expr) => { $only };
    ($first:expr, $($rest:expr),+) => {{
        let rest = slowest!($($rest),+);
        if $first < rest { $first } else { rest }
    }};
}

// what was matched can be said as text
macro_rules! report {
    ($what:expr) => {
        println!("{} is {:?}", stringify!($what), $what)
    };
}

// a tree is any one token, or brackets with whatever is in them
macro_rules! count_trees {
    () => { 0usize };
    ($head:tt $($tail:tt)*) => { 1usize + count_trees!($($tail)*) };
}

// repetitions inside repetitions
macro_rules! plates {
    ($( $plate:ident : [ $($jewel:expr),* ] );* $(;)?) => {
        vec![$( (stringify!($plate), vec![$($jewel),*]) ),*]
    };
}

// a type, a literal, and an operator handed over as a tree
macro_rules! gauge {
    ($kind:ty, $limit:literal, $op:tt) => {{
        let reading: $kind = $limit;
        reading $op reading
    }};
}

// statements: what the macro declares under a name of the caller's is the caller's
macro_rules! set_hands {
    ($hour:ident, $minute:ident = $at:expr) => {
        let $hour = $at / 60;
        let $minute = $at % 60;
    };
}

// square and curly brackets call a macro as well as round ones do
macro_rules! beats {
    [$($b:expr),*] => { 0 $(+ $b)* };
}

struct Movement {
    jewels: u8,
}

macro_rules! movement {
    { jewels: $j:expr } => { Movement { jewels: $j } };
}

fn main() {
    tick!();
    tick! {}
    println!("{}", doubled!(2 + 3));
    println!("{}", doubled!(doubled!(1 + 1)) + 1);
    println!("{} / {} / {}", wind!(fully), wind!(by 4 + 1), wind!(3 => 7));
    println!("{:?}", train!(centre, third, escape));
    let idle: [u32; 0] = train!();
    println!("{:?} {:?}", train!(escape,), idle);
    println!("{} {} {}", slowest!(8), slowest!(9, 4), slowest!(7, 3 + 3, 5, 11));
    report!(centre() / escape());
    report!(wind!(by 2));
    report!("a\tliteral");
    println!("{} {} {}", count_trees!(), count_trees!(a), count_trees!(a (b c) [d] {e f g} + 'x'));
    println!("{:?}", plates!(top: [1, 2]; bottom: [3]; bridge: []));
    let none: Vec<(&str, Vec<u8>)> = plates!();
    println!("{:?}", none);
    println!("{} {} {}", gauge!(i64, 40, *), gauge!(u8, 7, +), gauge!(f64, 2.5, /));
    set_hands!(hour, minute = 7 * 60 + 42);
    println!("{hour}:{minute}");
    println!("{} {}", beats![5, 5, 8], beats![]);
    let m = movement! { jewels: 17 };
    println!("{}", m.jewels);
}
