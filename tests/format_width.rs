// A width or a precision that is not written in the format string but taken from an
// argument: `{:>width$}`, `{:1$}`, `{:.places$}` and `{:.*}`.
use std::fmt::{self, Write};

struct Plank(&'static str);

impl fmt::Display for Plank {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        f.pad(self.0)
    }
}

fn ruler(width: usize) -> String {
    format!("{:-<width$}", "")
}

fn main() {
    // by name: a variable in scope, or an argument that is given a name
    let width = 9;
    let grain = "oak";
    println!("[{:>width$}]", grain);
    println!("[{:<width$}]", grain);
    println!("[{:^width$}]", grain);
    println!("[{:*^width$}]", grain);
    println!("[{grain:>width$}]");
    println!("[{:>span$}]", grain, span = 5);
    println!("[{:span$}]", 42, span = width - 3);

    // numbers: the sign, the zero flag and a fill all meet a width that is looked up
    let cut = -17;
    println!("[{:0width$}]", cut);
    println!("[{:+0width$}]", 17);
    println!("[{:0>width$}]", cut);
    println!("[{:#0width$x}]", 255);
    println!("[{:#width$b}]", 5u8);
    println!("[{:width$.2}]", 2.0f64 / 3.0);

    // by position: the argument at that index, which may be printed as well
    println!("[{:>1$}]", grain, 7);
    println!("[{:1$}|{1}]", 'x', 4);
    println!("[{0:>0$}]", 6usize);

    // a precision that is looked up: how many decimals, or how much of the text
    let places = 3;
    println!("{:.places$}", 2.0f64.sqrt());
    println!("{:.1$}", 2.0f64.sqrt(), 1);
    println!("{:.places$}", "lumber");
    println!("[{:>width$.places$}]", 1.5);
    println!("[{:>width$.places$}]", "timber");
    println!("[{:1$.2$}]", 10.0 / 3.0, 8, 2);

    // `.*` takes two arguments: first the precision, then what to print
    println!("{:.*}", 2, 1.23456);
    println!("{:.*} and {:.*}", 0, 9.87, 4, "chestnut");
    println!("[{:>10.*}]", 3, "walnut");
    println!("[{:>width$.*}]", 1, 0.25);
    let length = 7.0 / 8.0;
    println!("{length:.*}", 2);

    // debug, too
    println!("[{:>width$?}] [{:<width$?}] [{:>+width$.1?}]", 7, 2.5, 0.75);
    println!("[{:>width$?}] [{:width$?}] [{:3$.4$?}]", Some(3), "ash", [0.125, 2.0], width / 2, places - 1);

    // a Display of the program's own sees the width when it asks to be padded
    println!("[{:>width$}]", Plank("teak"));
    println!("[{:.<w$}]", Plank("elm"), w = 6);
    println!("[{:1$}]", Plank("yew"), 0);

    // an argument that is a width in one place and printed in another is worked out once
    let mut asked = 0;
    let mut measure = || {
        asked += 1;
        5
    };
    println!("[{:>1$}] {1}", "fir", measure());
    println!("asked {}", asked);

    // in the other macros that format
    let line = format!("{:>w$}|{:<w$}|", "a", "b", w = 3);
    assert_eq!(line, "  a|b  |", "padded to {:>1$}", 3, 2);
    let mut out = String::new();
    write!(out, "{:>width$}", "pine").unwrap();
    println!("{}", out);
    println!("{}", ruler(12));
    eprintln!("{:>width$}", "to stderr");
}
