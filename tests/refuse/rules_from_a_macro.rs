// The rules of a macro that another macro writes. What is wrong with them is
// pointed at where the rules were written: in the macro that writes them, or
// in its call, if that is where they came from.

// Written in the macro.
macro_rules! rigged {
    () => {
        macro_rules! stayed {
            ($mast:spar) => {
                0
            };
            ($fore:expr $aft:expr) => {
                1
            };
        }
    };
}

rigged!();

// Handed to it whole.
macro_rules! fitted_out {
    ($($rules:tt)*) => {
        macro_rules! shrouded {
            $($rules)*
        }
    };
}

fitted_out!(($port:expr $starboard:expr) => { 0 }; ($port:expr) => 1; ratline => { 2 });

// The `$` of each variable is handed to it. One token, written many times:
// the first time it is where it came from, and each time after that it is
// where the macro wrote it.
macro_rules! tarred {
    ($d:tt) => {
        macro_rules! served {
            ($d rope:expr) => {
                $d rope
            };
            ($d rope:expr $d yarn:expr) => {
                1
            };
            ($d rope) => {
                2
            };
            ($d rope:expr, $d rope:expr) => {
                3
            };
        }
    };
}

tarred!($);

// And so with any token that is written twice.
macro_rules! parcelled {
    ($canvas:tt) => {
        macro_rules! wormed {
            () => $canvas;
            $canvas => {
                1
            };
        }
    };
}

parcelled!(7);

// What a variable of such a macro writes is where the variable is: and that
// is where the macro that made the rules wrote its `$`.
macro_rules! rigged {
    ($d:tt) => {
        macro_rules! bent {
            ($d sail:ident) => {
                if true $d sail
            };
        }
        macro_rules! reeved {
            ($d line:tt) => {
                rove!($d line)
            };
        }
        macro_rules! rove {
            ($d line:tt) => {{
                let fall: u8 = $d line;
                fall
            }};
        }
    };
}

rigged!($);

fn aloft() {
    bent!(jib);
}

fn alow() -> u8 {
    reeved!(fn)
}

fn main() {
    println!("{}", 0);
}
