// What is worked out first. The arguments of a format string are worked out in the
// order they are written, each one once, whatever order the string uses them in.
// An assignment works out its value, and then the place the value goes to.
use std::fmt::Write;
use std::ops::{AddAssign, Index, IndexMut};

// the value handed in, having said that it was asked for
fn seen<T>(log: &mut Vec<&'static str>, what: &'static str, value: T) -> T {
    log.push(what);
    value
}

fn slot<'a>(log: &mut Vec<&'static str>, cells: &'a mut [i32; 4], at: usize) -> &'a mut i32 {
    log.push("slot");
    &mut cells[at]
}

fn corner<'a>(log: &mut Vec<&'static str>, pair: &'a mut (i32, String)) -> &'a mut (i32, String) {
    log.push("corner");
    pair
}

// a shelf that keeps its own account of what was done to it
struct Shelf {
    jars: Vec<i32>,
    account: Vec<&'static str>,
}

impl Shelf {
    fn weigh(&mut self) -> i32 {
        self.account.push("weigh");
        40
    }
}

impl Index<usize> for Shelf {
    type Output = i32;
    fn index(&self, at: usize) -> &i32 {
        &self.jars[at]
    }
}

impl IndexMut<usize> for Shelf {
    fn index_mut(&mut self, at: usize) -> &mut i32 {
        self.account.push("index_mut");
        &mut self.jars[at]
    }
}

#[derive(Debug)]
struct Tally(i32);

impl AddAssign<i32> for Tally {
    fn add_assign(&mut self, more: i32) {
        self.0 += more;
    }
}

fn main() {
    // used back to front
    let mut log = Vec::new();
    let line = format!("{1}-{0}", seen(&mut log, "first", 'a'), seen(&mut log, "second", 'b'));
    println!("{} {:?}", line, log);

    // one that is used twice is worked out once, and in its turn
    let mut log = Vec::new();
    println!("{} {} {1} {0} {1}", seen(&mut log, "p", 1), seen(&mut log, "q", 2));
    println!("{:?}", log);
    let mut log = Vec::new();
    println!("{0} {0} {1}", seen(&mut log, "twice", 3), seen(&mut log, "once", 4));
    println!("{:?}", log);

    // the ones with names come after the ones without, as they are written
    let mut log = Vec::new();
    println!(
        "{last} {} {first}",
        seen(&mut log, "plain", "m"),
        first = seen(&mut log, "named first", "n"),
        last = seen(&mut log, "named last", "o")
    );
    println!("{:?}", log);

    // a width and a precision are arguments like the others
    let mut log = Vec::new();
    println!(
        "[{:.*}] [{:>wide$}] [{:2$}]",
        seen(&mut log, "places", 2),
        seen(&mut log, "ratio", 0.125),
        seen(&mut log, "five", 5),
        seen(&mut log, "word", "ox"),
        wide = seen(&mut log, "wide", 6)
    );
    println!("{:?}", log);
    let mut log = Vec::new();
    println!("[{1:>0$}] [{1:<0$}]", seen(&mut log, "width", 4), seen(&mut log, "text", "ab"));
    println!("{:?}", log);

    // one that is printed, and is the width of another as well
    let mut log = Vec::new();
    println!("[{0}] [{1}] [{2:>1$}]", seen(&mut log, "a", 'a'), seen(&mut log, "six", 6), seen(&mut log, "c", 'c'));
    println!("{:?}", log);

    // the same for the macros that write somewhere else
    let mut log = Vec::new();
    let mut out = String::new();
    write!(out, "{2}{1}{0}", seen(&mut log, "x", 'x'), seen(&mut log, "y", 'y'), seen(&mut log, "z", 'z')).unwrap();
    writeln!(out, " {1:?} {0:?}", seen(&mut log, "left", Some(1)), seen(&mut log, "right", [2])).unwrap();
    print!("{}", out);
    println!("{:?}", log);

    // an assignment: the value, then the place
    let mut log = Vec::new();
    let mut cells = [0; 4];
    cells[seen(&mut log, "index", 2)] = seen(&mut log, "value", 9);
    *slot(&mut log, &mut cells, 0) = seen(&mut log, "value", 7);
    println!("{:?} {:?}", cells, log);

    let mut log = Vec::new();
    let mut pair = (0, String::new());
    corner(&mut log, &mut pair).0 = seen(&mut log, "number", 3);
    corner(&mut log, &mut pair).1 = seen(&mut log, "text", String::from("three"));
    println!("{:?} {:?}", pair, log);

    let mut log = Vec::new();
    let mut names = vec![String::from("ash"), String::from("elm")];
    names[seen(&mut log, "index", 1)] = seen(&mut log, "value", String::from("oak"));
    let mut rows = vec![[0u8; 2]; 2];
    rows[seen(&mut log, "row", 1)][seen(&mut log, "column", 0)] = seen(&mut log, "byte", 8);
    println!("{:?} {:?} {:?}", names, rows, log);

    // through an `index_mut` of one's own, too
    let mut shelf = Shelf { jars: vec![0; 3], account: Vec::new() };
    shelf[1] = shelf.weigh();
    shelf[2] = shelf[1] + 2;
    println!("{:?} {:?}", shelf.jars, shelf.account);

    // `+=` on numbers: what is added, then the place it is added to
    let mut log = Vec::new();
    cells[seen(&mut log, "index", 3)] += seen(&mut log, "value", 5);
    *slot(&mut log, &mut cells, 1) -= seen(&mut log, "value", 2);
    let mut ratios = [1.5, 2.5];
    ratios[seen(&mut log, "which", 0)] *= seen(&mut log, "by", 2.0);
    println!("{:?} {:?} {:?}", cells, ratios, log);

    // `+=` that a type gives a meaning to: the place, then what is added
    let mut log = Vec::new();
    names[seen(&mut log, "index", 0)] += seen(&mut log, "text", "en");
    let mut tallies = [Tally(1), Tally(2)];
    tallies[seen(&mut log, "tally", 1)] += seen(&mut log, "more", 10);
    println!("{:?} {:?} {:?}", names, tallies, log);
}
