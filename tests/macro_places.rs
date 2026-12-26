// Every place that a macro can be called from, in a signal box.

use std::collections::HashMap;

// where an expression goes
macro_rules! minutes {
    ($hours:expr, $past:expr) => {
        $hours * 60 + $past
    };
}

// where statements go: several of them, and the names handed in are the caller's
macro_rules! set_points {
    ($($lever:ident = $lie:expr),* $(,)?) => {
        $( let $lever = $lie; )*
    };
}

// statements that end in a value
macro_rules! tally {
    ($($wagons:expr),*) => {
        let mut total = 0;
        $( total += $wagons; )*
        total
    };
}

// where items go
macro_rules! signal {
    ($name:ident, $($aspect:ident),+) => {
        #[derive(Debug, Clone, Copy, PartialEq)]
        enum $name {
            $($aspect),+
        }

        impl $name {
            fn all() -> Vec<$name> {
                vec![$($name::$aspect),+]
            }

            fn shown(self) -> &'static str {
                match self {
                    $($name::$aspect => stringify!($aspect)),+
                }
            }
        }
    };
}

// inside an `impl`
macro_rules! readers {
    ($($field:ident : $kind:ty),*) => {
        $(
            fn $field(&self) -> $kind {
                self.$field.clone()
            }
        )*
    };
}

// inside a trait
macro_rules! duties {
    ($($duty:ident),*) => {
        $( fn $duty(&self) -> String; )*
    };
}

// where a pattern goes
macro_rules! pair {
    ($near:pat, $far:pat) => {
        ($near, $far)
    };
}

macro_rules! up_to {
    ($most:literal) => {
        0..=$most
    };
}

// where a type goes
macro_rules! roster {
    ($who:ty) => {
        Vec<(String, $who)>
    };
}

macro_rules! ledger {
    ($key:ty => $value:ty) => {
        HashMap<$key, $value>
    };
}

// rules that begin with a mark of their own, for the macro's own use
macro_rules! shunted {
    (@done [$($done:expr),*]) => {
        [$($done),*]
    };
    (@done [$($done:expr),*] $next:expr $(, $rest:expr)*) => {
        shunted!(@done [$next $(, $done)*] $($rest),*)
    };
    ($($all:expr),*) => {
        shunted!(@done [] $($all),*)
    };
}

// a macro that is handed the name of another
macro_rules! both_lines {
    ($each:ident) => {
        [$each!(up, 1), $each!(down, 2)]
    };
}

macro_rules! line_name {
    ($line:ident, $number:expr) => {
        format!("{} line, platform {}", stringify!($line), $number)
    };
}

// a macro that writes a macro
macro_rules! make_scale {
    ($name:ident, $by:expr) => {
        macro_rules! $name {
            ($length:expr) => {
                $length * $by
            };
        }
    };
}

make_scale!(in_chains, 80);

// things in a row with `;` between them, and one that may be there or not
macro_rules! timetable {
    ($($stop:literal at $hour:literal : $minute:literal);+ $(;)?) => {
        vec![$(($stop, minutes!($hour, $minute))),+]
    };
}

macro_rules! whistle {
    ($blasts:expr $(, held $long:expr)?) => {{
        let mut sound = String::new();
        for _ in 0..$blasts {
            sound.push_str("peep ");
        }
        $( for _ in 0..$long { sound.push_str("PEEEP "); } )?
        sound.trim_end().to_string()
    }};
}

// a name from an outer row, used in an inner one
macro_rules! connections {
    ($($from:literal => [$($to:literal),*]),* $(,)?) => {
        vec![$($(($from, $to),)*)*]
    };
}

// nothing at all
macro_rules! out_of_use {
    ($($anything:tt)*) => {};
}

signal!(Aspect, Danger, Caution, Clear);

const FIRST_TRAIN: u32 = minutes!(5, 42);
static LAST_TRAIN: u32 = minutes!(23, minutes!(0, 8));

out_of_use!(fn never_written() -> u32 { 0 });

struct Train {
    headcode: String,
    coaches: u8,
    calls: roster!(u32),
}

impl Train {
    readers!(headcode: String, coaches: u8);

    fn long(&self) -> bool {
        self.coaches() > 8
    }
}

trait Signalman {
    duties!(offer, accept);

    fn both(&self) -> String {
        format!("{} / {}", self.offer(), self.accept())
    }
}

struct Cabin {
    name: &'static str,
}

macro_rules! bell_codes {
    ($($duty:ident => $beats:literal),*) => {
        $(
            fn $duty(&self) -> String {
                format!("{} rings {}", self.name, $beats)
            }
        )*
    };
}

impl Signalman for Cabin {
    bell_codes!(offer => "3-1", accept => "2");
}

fn busiest(counts: &ledger!(String => u32)) -> Option<(&String, &u32)> {
    counts.iter().max_by_key(|pair!(_, count)| **count)
}

fn grade(late: u32) -> &'static str {
    match late {
        up_to!(1) => "on time",
        up_to!(9) => "late",
        _ => "very late",
    }
}

fn last_wagon() -> u32 {
    let brake_van = 1;
    tally! { 20, 20, brake_van }
}

macro_rules! next_train {
    () => {
        Some(7).filter(|coaches| *coaches > 4)
    };
}

fn offered_and_accepted() -> Option<u32> {
    next_train! {}?;
    next_train! {}.map(|coaches: u32| coaches + 1)
}

fn main() {
    println!("{} {} {}", minutes!(1, 5), FIRST_TRAIN, LAST_TRAIN);
    println!("{} {}", minutes!(2, 0).to_string().len(), -minutes!(0, 7) + 10);

    set_points!(north = "normal", south = "reverse",);
    println!("{} {}", north, south);
    set_points!();

    let goods = {
        tally! { 12, 30, 8 }
    };
    println!("{} {}", goods, last_wagon());

    for aspect in Aspect::all() {
        print!("{}={:?} ", aspect.shown(), aspect);
    }
    println!("{}", Aspect::Clear == Aspect::all()[2]);

    let express = Train {
        headcode: String::from("1A23"),
        coaches: minutes!(0, 11),
        calls: vec![(String::from("Reading"), minutes!(10, 2))],
    };
    println!("{} {} {} {:?}", express.headcode(), express.coaches(), express.long(), express.calls);

    println!("{}", Cabin { name: "Shap Summit" }.both());

    let mut seen: ledger!(String => u32) = HashMap::new();
    for (traffic, trains) in [("goods", 4), ("mail", 9), ("local", 6)] {
        seen.insert(traffic.to_string(), trains);
    }
    println!("{:?}", busiest(&seen));

    let pair!(first, pair!(second, third)) = (1, (2, 3));
    println!("{} {} {}", first, second, third);
    if let pair!(Some(early), _) = (Some(4), 'x') {
        println!("{} {} {} {}", early, grade(1), grade(7), grade(30));
    }

    println!("{:?} {:?}", shunted!(1, 2, 3, 4), shunted!("only"));
    println!("{:?}", both_lines!(line_name));
    println!("{} {}", in_chains!(3), in_chains!(1 + 1));

    let calls = timetable!("Ash Vale" at 9:05; "Brookwood" at 9:17; "Woking" at 10:01;);
    println!("{:?}", calls);
    println!("[{}] [{}] [{}]", whistle!(2), whistle!(1, held 2), whistle!(0));

    let links = connections!("Crewe" => ["Chester", "Stafford"], "Rhyl" => [], "Bangor" => ["Holyhead"]);
    println!("{:?}", links);

    // A call in braces is a statement by itself: what follows is not a part of it.
    let mut log = Vec::new();
    macro_rules! entered {
        ($what:expr) => {
            log.push($what)
        };
    }
    entered! { "line clear" }
    [1, 2].len();
    entered!("train entering section");
    entered!["train out of section"];
    println!("{:?}", log);

    // Unless a method call or a `?` follows the braces: then the call is
    // where an expression starts, and the statement is all of that.
    macro_rules! beats {
        ($($bell:expr),+) => {
            vec![$($bell),+]
        };
    }
    beats! { 3, 1 }.iter().for_each(|bell| print!("{} ", bell));
    beats! { 2 }
        .push(4);
    println!("{:?}", offered_and_accepted());

    let waits = [minutes!(0, 3); 2];
    let slots = [0u8; minutes!(0, 4)];
    println!("{:?} {}", waits, slots.len());
    let clear = |late: u32| grade(minutes!(0, late));
    println!("{} {}", clear(0), if minutes!(1, 0) > 59 { "a full hour" } else { "less" });
}
