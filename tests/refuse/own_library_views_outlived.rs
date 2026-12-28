// What a method of the library hands back, where that is a view of what it
// was lent: the thing is lent for as long as the view is used. Each function
// changes the thing, or gives it away, while the view is still to be used.

use std::borrow::Borrow;
use std::error::Error;
use std::ffi::{OsStr, OsString};
use std::fmt;
use std::fs::{File, OpenOptions};
use std::io::{self, BufRead, BufReader, BufWriter, Cursor, Read, Write};
use std::path::{Path, PathBuf};
use std::process::Command;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::mpsc;
use std::thread;

fn a_result_given_away() {
    let answer: Result<String, u8> = Ok(String::from("aye"));
    let heard = answer.as_deref();
    let given = answer;
    println!("{:?} {:?}", heard, given);
}

fn a_path_added_to() {
    let mut berth = PathBuf::from("quay");
    let seen: &Path = berth.as_ref();
    berth.push("north");
    println!("{}", seen.display());
}

fn a_path_added_to_while_lent() {
    let mut berth = PathBuf::from("quay");
    let lent: &Path = berth.borrow();
    berth.push("north");
    println!("{}", lent.display());
}

fn text_added_to() {
    let mut text = OsString::from("fore");
    let part: &OsStr = text.as_ref();
    text.push("mast");
    println!("{:?}", part);
}

fn a_handle_joined() {
    let worker = thread::spawn(|| 5);
    let its_thread = worker.thread();
    let made = worker.join().unwrap();
    println!("{} {:?}", made, its_thread.id());
}

fn a_thread_let_go() {
    let here = thread::current();
    let name = here.name();
    drop(here);
    println!("{:?}", name);
}

fn a_receiver_let_go() {
    let (sender, receiver) = mpsc::channel();
    sender.send(1).unwrap();
    let mut waiting = receiver.iter();
    drop(receiver);
    println!("{:?}", waiting.next());
}

fn a_receiver_given_away() {
    let (sender, receiver) = mpsc::channel();
    sender.send(1).unwrap();
    let mut waiting = receiver.try_iter();
    let given = receiver;
    println!("{:?}", waiting.next());
    drop(given);
}

fn a_cursor_moved_on() {
    let mut cursor = Cursor::new(vec![1u8, 2, 3]);
    let bytes = cursor.get_ref();
    cursor.set_position(1);
    println!("{:?}", bytes);
}

fn a_cursor_asked_while_written_to() {
    let mut cursor = Cursor::new(vec![1u8, 2, 3]);
    let bytes = cursor.get_mut();
    let at = cursor.position();
    bytes.push(4);
    println!("{}", at);
}

fn a_cursor_asked_while_lent() {
    let mut cursor = Cursor::new(vec![1u8, 2, 3]);
    let reader = Read::by_ref(&mut cursor);
    let at = cursor.position();
    let mut one = [0u8; 1];
    reader.read(&mut one).unwrap();
    println!("{}", at);
}

fn a_reader_read_from() {
    let mut reader = BufReader::new(Cursor::new(b"one\ntwo\n".to_vec()));
    let inside = reader.get_ref();
    let mut line = String::new();
    reader.read_line(&mut line).unwrap();
    println!("{} {}", inside.position(), line);
}

fn a_writer_written_to() {
    let mut writer = BufWriter::new(Vec::new());
    let inside = writer.get_ref();
    writer.write_all(b"heave").unwrap();
    println!("{}", inside.len());
}

fn text_added_to_while_escaped() {
    let mut label = String::from("a\tb");
    let escaped = label.escape_default();
    label.push('!');
    let all: String = escaped.collect();
    println!("{}", all);
}

fn one_that_is_in_no_variable() {
    let name = thread::current().name();
    println!("{:?}", name);
}

fn a_file_asked_while_lent(mut file: File) {
    let reader = Read::by_ref(&mut file);
    let length = file.metadata().unwrap().len();
    let mut text = String::new();
    reader.read_to_string(&mut text).unwrap();
    println!("{} {}", length, text);
}

fn what_is_written_to_flushed_while_lent() {
    let mut out = io::stdout();
    let writer = out.by_ref();
    out.flush().unwrap();
    writer.write_all(b"late\n").unwrap();
}

fn bytes_counted_while_lent() {
    let soundings = [3u8, 5, 8];
    let mut left: &[u8] = &soundings;
    let reader = left.by_ref();
    let count = left.len();
    let mut two = [0u8; 2];
    reader.read_exact(&mut two).unwrap();
    println!("{} {:?}", count, two);
}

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

fn a_writer_of_the_programs_own_read_while_lent() {
    let mut tally = Tally { written: 0 };
    let writer = tally.by_ref();
    let so_far = tally.written;
    writer.write_all(b"seven").unwrap();
    println!("{}", so_far);
}

fn a_handle_of_a_scope_joined() {
    let made = thread::scope(|scope| {
        let worker = scope.spawn(|| 12);
        let its_thread = worker.thread();
        let made = worker.join().unwrap();
        println!("{:?}", its_thread.id());
        made
    });
    println!("{}", made);
}

fn bytes_that_are_no_text_given_away() {
    let refused = String::from_utf8(vec![104, 105, 255]).unwrap_err();
    let bytes = refused.as_bytes();
    let given = refused.into_bytes();
    println!("{:?} {:?}", bytes, given);
}

fn a_command_set_up_twice_at_once() {
    let mut tool = Command::new("echo");
    let first = tool.arg("neap");
    tool.arg("spring");
    first.arg("flood");
}

fn a_command_named_while_set_up() {
    let mut tool = Command::new("echo");
    let name = tool.get_program();
    tool.arg("spring");
    println!("{:?}", name);
}

fn a_command_that_is_in_no_variable() {
    let tool = Command::new("echo").arg("neap");
    println!("{:?}", tool.get_program());
}

fn a_way_to_open_set_up_twice_at_once(at: &Path) {
    let mut how = OpenOptions::new();
    let writing = how.write(true);
    how.create(true);
    println!("{}", writing.open(at).is_ok());
}

fn a_number_read_while_lent() {
    let mut hits = AtomicUsize::new(5);
    let slot = hits.get_mut();
    let seen = hits.load(Ordering::SeqCst);
    *slot += 1;
    println!("{}", seen);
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

fn an_error_given_away() {
    let failed: Box<dyn Error> = Box::new(Listing { under: Leak });
    let cause = failed.source();
    let given = failed;
    println!("{:?} {}", cause.map(|under| under.to_string()), given);
}

fn a_range_taken_apart() {
    let words = String::from("ebb")..=String::from("flood");
    let first = words.start();
    let (low, high) = words.into_inner();
    println!("{} {} {}", first, low, high);
}

fn rows_that_outlive_their_parts() {
    let name = String::from("ebbtide");
    let parts = vec![&name[..3], &name[3..]];
    let rows = vec![vec![&name[..1]], vec![&name[6..]]];
    let twice = parts.repeat(2);
    let flat = rows.concat();
    drop(parts);
    drop(rows);
    let given = name;
    println!("{:?} {:?} {}", twice, flat, given);
}

fn the_greater_of_two_outlives_one() {
    let ebb = String::from("ebb");
    let flood = String::from("flood");
    let later = std::cmp::max(&ebb, &flood);
    drop(ebb);
    println!("{}", later);
}

fn the_lesser_of_two_outlives_the_other() {
    let ebb = String::from("ebb");
    let mut flood = String::from("flood");
    let sooner = std::cmp::min(&ebb, &flood);
    flood.push('s');
    println!("{}", sooner);
}

fn main() {
    a_result_given_away();
    a_path_added_to();
    a_path_added_to_while_lent();
    text_added_to();
    a_handle_joined();
    a_thread_let_go();
    a_receiver_let_go();
    a_receiver_given_away();
    a_cursor_moved_on();
    a_cursor_asked_while_written_to();
    a_cursor_asked_while_lent();
    a_reader_read_from();
    a_writer_written_to();
    text_added_to_while_escaped();
    one_that_is_in_no_variable();
    a_file_asked_while_lent(File::open("nowhere").unwrap());
    what_is_written_to_flushed_while_lent();
    bytes_counted_while_lent();
    a_writer_of_the_programs_own_read_while_lent();
    a_handle_of_a_scope_joined();
    bytes_that_are_no_text_given_away();
    a_command_set_up_twice_at_once();
    a_command_named_while_set_up();
    a_command_that_is_in_no_variable();
    a_way_to_open_set_up_twice_at_once(Path::new("nowhere"));
    a_number_read_while_lent();
    an_error_given_away();
    a_range_taken_apart();
    rows_that_outlive_their_parts();
    the_greater_of_two_outlives_one();
    the_lesser_of_two_outlives_the_other();
}
