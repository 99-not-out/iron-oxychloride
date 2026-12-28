// A File is shut when its owner is done with it: there and then, and not
// whenever something else comes by to tidy up. The system keeps count of
// what a program has open, and that count is what is looked at here; and
// whoever reads the other end of a pipe is told of the end.

use std::fs::{self, File, OpenOptions};
use std::io::{BufRead, BufReader, BufWriter, Read, Write};
use std::process::{Command, Stdio};
use std::thread;

// How many things the program has open, the system says.
fn open_now() -> usize {
    fs::read_dir("/dev/fd").unwrap().count()
}

struct Logbook {
    page: File,
    entries: u32,
}

impl Logbook {
    fn begin(name: &str) -> Logbook {
        Logbook { page: File::create(name).unwrap(), entries: 0 }
    }

    fn enter(&mut self, line: &str) {
        writeln!(self.page, "{}", line).unwrap();
        self.entries += 1;
    }
}

fn stamp(n: usize) {
    let mut chit = File::create(format!("chit{}.txt", n % 4)).unwrap();
    chit.write_all(b"passed\n").unwrap();
}

fn charts(count: usize) -> Vec<File> {
    (0..count).map(|i| File::create(format!("chart{}.txt", i)).unwrap()).collect()
}

fn reopened(name: &str) -> File {
    OpenOptions::new().append(true).open(name).unwrap()
}

// What is only lent a File does not shut it: these four are.
fn hail(out: &mut dyn Write, words: &str) {
    out.write_all(words.as_bytes()).unwrap();
}

fn trumpet<'a>(out: &'a mut File) -> Box<dyn Write + 'a> {
    Box::new(out)
}

fn muster<R: BufRead>(roll: R) -> usize {
    roll.lines().count()
}

fn muster_any(roll: &mut dyn BufRead) -> usize {
    roll.lines().count()
}

fn main() {
    let at_rest = open_now();
    let more = |label: &str| println!("{}: {} more", label, open_now() - at_rest);

    {
        let mut note = File::create("note.txt").unwrap();
        note.write_all(b"all well\n").unwrap();
        more("a file in its block");
    }
    more("after the block");

    for n in 0..300 {
        stamp(n);
    }
    more("after 300 chits were stamped");

    let first = File::create("first.txt").unwrap();
    more("one held");
    drop(first);
    more("and dropped");

    let mut book = Logbook::begin("log.txt");
    book.enter("weighed anchor");
    book.enter("set the jib");
    more("a logbook");
    println!("{} entries", book.entries);
    drop(book);
    more("the logbook shut");

    let mut rack = charts(5);
    more("five charts");
    rack.pop();
    more("one put away");
    rack.truncate(2);
    more("three more put away");
    let kept = rack.remove(0);
    rack.clear();
    more("the rack cleared, one chart kept out");
    drop(kept);
    more("and that one put away");

    let mut spare: Option<File> = Some(File::create("spare.txt").unwrap());
    more("a spare");
    let taken = spare.take();
    more("taken out");
    drop(taken);
    more("and let go");

    let mut hand = File::create("watch1.txt").unwrap();
    hand.write_all(b"first watch\n").unwrap();
    hand = File::create("watch2.txt").unwrap();
    hand.write_all(b"second watch\n").unwrap();
    more("the watch changed");
    drop(hand);

    let mut text = String::new();
    File::open("note.txt").unwrap().read_to_string(&mut text).unwrap();
    more("read in passing");
    print!("{}", text);

    let _ = File::create("unwanted.txt");
    more("made and not wanted");

    if let Ok(found) = File::open("log.txt") {
        let lines = BufReader::new(found).lines().count();
        println!("{} lines in the log", lines);
    }
    more("counted");

    {
        let mut fair = BufWriter::new(File::create("fair.txt").unwrap());
        writeln!(fair, "a fair copy").unwrap();
        more("a fair copy being written");
    }
    more("the fair copy done");
    println!("{}", fs::read_to_string("fair.txt").unwrap().trim_end());

    let below = File::create("below.txt").unwrap();
    let crew = thread::spawn(move || {
        let mut below = below;
        below.write_all(b"stowed\n").unwrap();
    });
    crew.join().unwrap();
    more("handed to another thread, which is done");

    let sink: Box<dyn Write> = Box::new(reopened("log.txt"));
    more("a writer of some kind");
    drop(sink);
    more("and no writer");

    let keep = reopened("log.txt");
    let wrap = move || keep.metadata().unwrap().len() > 0;
    more("kept by a closure");
    println!("{}", wrap());
    drop(wrap);
    more("the closure gone");

    // A File that is lent stays open, whatever becomes of the borrower.
    let mut roster = File::create("roster.txt").unwrap();
    hail(&mut roster, "bosun\n");
    {
        let mut horn = trumpet(&mut roster);
        horn.write_all(b"cook\n").unwrap();
    }
    more("a borrowed trumpet put down");
    roster.write_all(b"gunner\n").unwrap();
    {
        let mut pen = BufWriter::new(&mut roster);
        pen.write_all(b"purser\n").unwrap();
    }
    more("a borrowed pen put down");
    roster.write_all(b"surgeon\n").unwrap();
    drop(roster);
    more("the roster shut");

    let mut roster = File::open("roster.txt").unwrap();
    println!("{} on the roster", BufReader::new(&mut roster).lines().count());
    more("read through a borrowed reader");
    println!("{} left, of {}", (&roster).bytes().count(), roster.metadata().unwrap().len());
    more("read through a reference");
    let mut roll = BufReader::new(roster);
    println!("{} {}", muster(&mut roll), muster_any(&mut roll));
    more("mustered twice over, lent each time");
    println!("{} {}", (&mut roll).lines().count(), roll.get_ref().metadata().unwrap().len());
    more("and once more");
    println!("{}", muster(roll));
    more("mustered and given away");

    let any: Box<dyn BufRead> = Box::new(BufReader::new(File::open("roster.txt").unwrap()));
    more("a reader of some kind");
    println!("{}", any.lines().count());
    more("read to its end");
    println!("{}", File::open("roster.txt").unwrap().bytes().count());
    more("its bytes counted");
    for name in BufReader::new(File::open("roster.txt").unwrap()).split(b'\n') {
        print!("{} ", name.unwrap().len());
    }
    println!();
    more("its names measured");

    // The same of a pipe to another program: lent, it stays open.
    let mut echo = Command::new("cat").stdin(Stdio::piped()).stdout(Stdio::piped()).spawn().unwrap();
    let mut pipe = echo.stdin.take().unwrap();
    {
        let mut lent: Box<dyn Write + '_> = Box::new(&mut pipe);
        lent.write_all(b"ahoy\n").unwrap();
    }
    pipe.write_all(b"ahoy again\n").unwrap();
    drop(pipe);
    let mut heard = String::new();
    echo.stdout.take().unwrap().read_to_string(&mut heard).unwrap();
    print!("{}", heard);
    println!("{}", echo.wait().unwrap().success());
    more("the echo over");

    // Whoever reads a pipe is told of the end when the last writer shuts it.
    assert!(Command::new("mkfifo").arg("speaking_tube").status().unwrap().success());
    let listener = thread::spawn(|| fs::read_to_string("speaking_tube").unwrap());
    {
        let mut tube = OpenOptions::new().write(true).open("speaking_tube").unwrap();
        tube.write_all(b"engine room, half ahead\n").unwrap();
    }
    print!("{}", listener.join().unwrap());
    more("the tube hung up");

    // And a program that has opened a great many files can still start another.
    for n in 0..3000 {
        stamp(n);
    }
    let said = Command::new("echo").arg("all hands").output().unwrap();
    print!("{}", String::from_utf8_lossy(&said.stdout));
    more("at the end");
}
