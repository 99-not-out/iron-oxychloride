// What a method of the library hands back, where that is a view of what it
// was lent: for as long as the view is used the thing is lent, and no
// longer. Each of these is over before the thing is changed or given away.

use std::borrow::Borrow;
use std::env;
use std::error::Error;
use std::ffi::{OsStr, OsString};
use std::fmt;
use std::fs::{self, File, OpenOptions};
use std::io::{self, BufRead, BufReader, BufWriter, Cursor, Read, Write};
use std::ops::RangeInclusive;
use std::path::{Path, PathBuf};
use std::process::{self, Command};
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::mpsc;
use std::thread;

fn shown<P: AsRef<Path>>(place: P) -> String {
    let place = place.as_ref();
    format!("<{}>", place.display())
}

fn as_it_is(place: &PathBuf) -> &Path {
    place.as_ref()
}

fn hailed(word: &str) -> Result<String, u8> {
    if word.is_empty() {
        Err(1)
    } else {
        Ok(word.to_uppercase())
    }
}

struct Log {
    kept_at: PathBuf,
    lines: BufReader<Cursor<Vec<u8>>>,
    read: usize,
}

impl Log {
    fn place(&self) -> &Path {
        self.kept_at.as_ref()
    }

    fn next_line(&mut self) -> Option<String> {
        let mut line = String::new();
        let count = self.lines.by_ref().read_line(&mut line).ok()?;
        self.read += 1;
        if count == 0 {
            None
        } else {
            Some(line.trim_end().to_string())
        }
    }
}

fn pour(mut into: impl Write, text: &str) {
    into.write_all(text.as_bytes()).unwrap();
}

fn all_of(from: &mut impl Read) -> String {
    let mut text = String::new();
    from.read_to_string(&mut text).unwrap();
    text
}

// a writer of the program's own
struct Tally {
    written: usize,
}

impl Write for Tally {
    fn write(&mut self, bytes: &[u8]) -> io::Result<usize> {
        self.written += bytes.len();
        Ok(bytes.len())
    }

    fn flush(&mut self) -> io::Result<()> {
        Ok(())
    }
}

#[derive(Debug)]
struct Leak;

impl fmt::Display for Leak {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        write!(f, "a leak")
    }
}

impl Error for Leak {}

#[derive(Debug)]
struct Listing {
    under: Leak,
}

impl fmt::Display for Listing {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        write!(f, "listing")
    }
}

impl Error for Listing {
    fn source(&self) -> Option<&(dyn Error + 'static)> {
        Some(&self.under)
    }
}

fn causes(of: &dyn Error) -> Vec<String> {
    let mut all = vec![of.to_string()];
    let mut at = of.source();
    while let Some(under) = at {
        all.push(under.to_string());
        at = under.source();
    }
    all
}

fn the_higher<'a>(one: &'a RangeInclusive<u32>, other: &'a RangeInclusive<u32>) -> &'a u32 {
    if one.end() > other.end() {
        one.end()
    } else {
        other.end()
    }
}

fn set_up(tool: &mut Command) -> &mut Command {
    tool.arg("slack").env("CLRUST_OWN_TIDE", "ebb")
}

fn main() {
    // a Result, looked at as what its String is a view of
    let answer = hailed("aye");
    let heard = matches!(answer.as_deref(), Ok("AYE"));
    let length = answer.as_deref().map(|word| word.len()).ok();
    let given = answer;
    println!("{} {:?} {:?}", heard, length, given);
    let mut kept = Vec::new();
    for word in ["port", "", "stop", "starboard"] {
        let got = hailed(word);
        match got.as_deref() {
            Ok("STOP") => break,
            Ok(word) => kept.push(word.to_string()),
            Err(_) => continue,
        }
    }
    println!("{:?}", kept);

    // a path, and the text of one
    let mut berth = PathBuf::from("quay");
    let seen: &Path = berth.as_ref();
    println!("{}", seen.display());
    berth.push("north");
    {
        let lent: &Path = berth.borrow();
        println!("{}", lent.display());
    }
    berth.push("seven");
    println!("{} {} {}", shown(&berth), shown("slip"), as_it_is(&berth).display());
    let mut text = OsString::from("fore");
    let part: &OsStr = text.as_ref();
    println!("{:?}", part);
    text.push("mast");
    println!("{:?}", text);

    // a thread's handle, and its name
    let worker = thread::Builder::new()
        .name(String::from("lookout"))
        .spawn(|| thread::current().name().map(|name| name.len()))
        .unwrap();
    let named = worker.thread().name().map(|name| name.to_string());
    println!("{:?} {:?}", named, worker.join().unwrap());
    let here = thread::current();
    let name = here.name().unwrap_or("none").to_string();
    drop(here);
    println!("{}", name);

    // what a channel has waiting
    let (sender, receiver) = mpsc::channel();
    for word in ["ebb", "slack", "flood", "spring"] {
        sender.send(word).unwrap();
    }
    drop(sender);
    let first_two: Vec<&str> = receiver.iter().take(2).collect();
    let third = receiver.try_iter().next();
    let first_of_the_rest = receiver.iter().next().unwrap();
    drop(receiver);
    println!("{:?} {:?} {}", first_two, third, first_of_the_rest);

    // what a reader, a writer and a cursor are wrapped round
    let mut cursor = Cursor::new(vec![1u8, 2, 3]);
    let length = cursor.get_ref().len();
    cursor.get_mut().push(4);
    let mut one = [0u8; 1];
    {
        let reader = Read::by_ref(&mut cursor);
        reader.read(&mut one).unwrap();
    }
    let mut rest = Vec::new();
    cursor.read_to_end(&mut rest).unwrap();
    println!("{} {:?} {:?} {:?}", length, one, rest, cursor.into_inner());

    let mut reader = BufReader::new(Cursor::new(b"one\ntwo\nthree\nfour\n".to_vec()));
    let head: Vec<String> = reader.by_ref().lines().take(2).map(|line| line.unwrap()).collect();
    let mut tail = String::new();
    reader.read_to_string(&mut tail).unwrap();
    println!("{:?} {:?} {}", head, tail, reader.get_ref().get_ref().len());

    let mut writer = BufWriter::new(Vec::new());
    for word in ["heave", "ho"] {
        writer.by_ref().write_all(word.as_bytes()).unwrap();
    }
    writer.flush().unwrap();
    let written = writer.get_ref().len();
    writer.get_mut().push(b'!');
    println!("{} {:?}", written, String::from_utf8(writer.into_inner().unwrap()));

    let mut log = Log {
        kept_at: PathBuf::from("ship.log"),
        lines: BufReader::new(Cursor::new(b"calm\nswell\n".to_vec())),
        read: 0,
    };
    let lines = (log.next_line(), log.next_line(), log.next_line());
    let place = log.place();
    let shown = place.display().to_string();
    log.read += 10;
    println!("{:?} {} {}", lines, shown, log.read);

    // text, written out with its escapes
    let mut label = String::from("a\tb");
    let escaped: String = label.escape_default().collect();
    let count = label.escape_default().count();
    label.push('!');
    println!("{} {} {}", escaped, count, label);

    // what opens a file, set up a step at a time; and the file, lent as a
    // writer and as a reader
    let kept_at = env::temp_dir().join(format!("clrust-own-library-views-{}", process::id()));
    let mut how = OpenOptions::new();
    how.write(true).create(true);
    let emptied = how.truncate(true);
    let mut file = emptied.open(&kept_at).unwrap();
    pour(Write::by_ref(&mut file), "wind ");
    pour(Write::by_ref(&mut file), "south-west");
    drop(file);
    let mut file = how.truncate(false).append(true).open(&kept_at).unwrap();
    {
        let lent = Write::by_ref(&mut file);
        lent.write_all(b", veering").unwrap();
    }
    let length = file.metadata().unwrap().len();
    drop(file);
    let mut file = File::open(&kept_at).unwrap();
    let mut four = [0u8; 4];
    Read::by_ref(&mut file).read_exact(&mut four).unwrap();
    let rest = all_of(Read::by_ref(&mut file));
    println!("{} {:?} {:?}", length, std::str::from_utf8(&four), rest);
    drop(file);
    fs::remove_file(&kept_at).unwrap();

    // the same of what is written to, and of bytes that are read
    let mut out = io::stdout();
    pour(out.by_ref(), "one line, ");
    pour(out.by_ref(), "in two parts\n");
    out.flush().unwrap();
    let mut tally = Tally { written: 0 };
    pour(tally.by_ref(), "seven");
    write!(tally.by_ref(), "{}", 11).unwrap();
    let soundings = [3u8, 5, 8, 13, 21];
    let mut left: &[u8] = &soundings;
    let mut two = [0u8; 2];
    left.by_ref().read_exact(&mut two).unwrap();
    println!("{} {:?} {:?}", tally.written, two, left);

    // a thread of a scope, and its handle
    let made = thread::scope(|scope| {
        let worker = scope.spawn(|| 12);
        let its_thread = worker.thread().id();
        let the_same = worker.thread().id() == its_thread;
        (worker.join().unwrap(), the_same)
    });
    println!("{:?}", made);

    // bytes that are no text
    let refused = String::from_utf8(vec![104, 105, 255]).unwrap_err();
    let count = refused.as_bytes().len();
    let first = refused.as_bytes()[0];
    println!("{} {} {:?}", count, first, refused.into_bytes());

    // a command, set up a step at a time
    let mut tool = Command::new("echo");
    tool.arg("neap");
    set_up(&mut tool).arg("spring");
    let more = tool.arg("flood");
    more.arg("ebb");
    for word in ["high", "low"] {
        tool.arg(word);
    }
    let name = tool.get_program().to_owned();
    let said = tool.output().unwrap();
    println!("{:?} {}", name, String::from_utf8(said.stdout).unwrap().trim());
    let at_once = Command::new("echo").arg("all").arg("at").arg("once").output().unwrap();
    println!("{}", String::from_utf8(at_once.stdout).unwrap().trim());

    // a number that threads share, changed by the one that owns it
    let mut hits = AtomicUsize::new(5);
    *hits.get_mut() += 1;
    let slot = hits.get_mut();
    *slot *= 2;
    println!("{}", hits.load(Ordering::SeqCst));

    // what an error was caused by
    let failed: Box<dyn Error> = Box::new(Listing { under: Leak });
    let all = causes(failed.as_ref());
    let has_one = failed.source().is_some();
    let given = failed;
    println!("{:?} {} {}", all, has_one, given);

    // the ends of a range
    let near = 2..=8;
    let far = 5..=20;
    let higher = *the_higher(&near, &far);
    let width = near.end() - near.start();
    let given = near;
    println!("{} {} {:?}", higher, width, given);

    // rows made of the parts of others
    let name = String::from("ebbtide");
    let (twice, flat) = {
        let parts = vec![&name[..3], &name[3..]];
        let rows = vec![vec![&name[..1]], vec![&name[6..]]];
        (parts.repeat(2), rows.concat())
    };
    println!("{:?} {:?}", twice, flat);
    let given = name;
    println!("{}", given);

    // the greater of two, which is one of them
    let ebb = String::from("ebb");
    let flood = String::from("flood");
    let later = std::cmp::max(&ebb, &flood);
    let sooner = std::cmp::min(&ebb, &flood).clone();
    println!("{} {}", later, sooner);
    let given = ebb;
    let deepest = std::cmp::max(given.len(), flood.len());
    println!("{} {}", given, deepest);
}
