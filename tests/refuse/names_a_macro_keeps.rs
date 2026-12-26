// Names that a macro and its caller do not share.

// `gauge` here is no variable of the lock-keeper's.
macro_rules! read_gauge {
    () => {
        gauge + 1
    };
}

// And `sluice` here is none that the lock-keeper can name.
macro_rules! open_sluice {
    () => {
        let sluice = 5;
    };
}

// Nor is a label of the caller's one that the macro can leave by.
macro_rules! leave_the_lock {
    () => {
        break 'lock;
    };
}

// Nor the macro's label one for the caller.
macro_rules! fill_chamber {
    ($work:expr) => {
        'chamber: loop {
            $work;
            break 'chamber;
        }
    };
}

// A macro that is written outside every method has no `self`.
macro_rules! own_depth {
    () => {
        self.depth
    };
}

// What a `for` of the macro's counts is the macro's.
macro_rules! each_barge {
    ($work:expr) => {
        for barge in 0..3 {
            $work;
        }
    };
}

// And a string of the caller's names nothing of the macro's.
macro_rules! with_toll {
    ($words:literal) => {{
        let toll = 3;
        format!($words)
    }};
}

struct Lock {
    depth: u32,
}

impl Lock {
    fn sounded(&self) -> u32 {
        own_depth!()
    }
}

fn upstream() -> i32 {
    let gauge = 4;
    read_gauge!()
}

fn downstream() -> i32 {
    open_sluice!();
    sluice
}

// What a macro writes knows the names that were there before the macro was
// defined: not the ones that came after.
fn waiting() -> i32 {
    macro_rules! barges_waiting {
        () => {
            queue + 1
        };
    }
    let queue = 2;
    barges_waiting!()
}

fn passing() -> u32 {
    let mut passes = 0;
    'lock: loop {
        passes += 1;
        leave_the_lock!();
    }
    passes
}

fn filling(passes: u32) {
    fill_chamber!({
        if passes > 0 {
            break 'chamber;
        }
    });
}

fn counting() -> i32 {
    let mut total = 0;
    each_barge!(total += barge);
    total
}

fn charging() -> String {
    with_toll!("{toll} pence")
}

fn main() {
    println!("{} {} {}", upstream(), downstream(), waiting());
    filling(passing());
    println!("{} {} {}", counting(), charging(), Lock { depth: 3 }.sounded());
}
