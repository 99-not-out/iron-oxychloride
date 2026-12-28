// Calls of the library's methods that no type fits: each is refused where it
// is written, in rustc's words, and none is left to be found out by Lisp
// when the program runs.

use std::collections::BTreeMap;
use std::rc::Rc;
use std::time::Duration;

struct Buoy(u8);

// what a method of `str` looks for is a char, text, chars, or a test of a char

fn by_number(log: &str) -> bool {
    log.contains(5)
}

fn by_fraction(log: &str) -> bool {
    log.starts_with(0.5)
}

fn by_truth(log: &str) -> bool {
    log.ends_with(false)
}

fn by_owned_text(log: &str) -> Option<usize> {
    log.find(String::from("reef"))
}

fn by_byte(log: &str) -> String {
    log.replace(b'r', "l")
}

fn by_struct(log: &str) -> bool {
    log.contains(Buoy(3))
}

fn by_vec(log: &str) -> Option<usize> {
    log.rfind(vec!['e', 'f'])
}

fn by_nothing(log: &str) -> &str {
    log.trim_matches(())
}

fn by_option(log: &str) -> Option<&str> {
    log.strip_prefix(Some('r'))
}

fn by_texts(log: &str) -> bool {
    log.contains(&["reef", "shoal"])
}

fn by_numbers(log: &str) -> bool {
    log.contains([1, 2])
}

fn by_pair(log: &str) -> bool {
    log.contains(('r', 'f'))
}

fn by_count(log: &str, fathoms: i64) -> Option<(&str, &str)> {
    log.split_once(fathoms)
}

fn by_lent_text(log: &str, mark: &mut String) -> bool {
    log.contains(mark)
}

fn by_map(log: &str, marks: &BTreeMap<char, u8>) -> bool {
    log.contains(marks)
}

fn by_lent_number(log: &str) -> bool {
    log.contains(&7)
}

fn by_bytes(log: &str, bytes: &[u8]) -> bool {
    log.starts_with(bytes)
}

fn by_lent_vec<'a>(log: &'a str, chars: &Vec<char>) -> &'a str {
    log.trim_start_matches(chars)
}

fn by_boxed_text(log: &str, mark: Box<str>) -> bool {
    log.contains(mark)
}

fn by_lent_box(log: &str, mark: &Box<String>) -> bool {
    log.ends_with(mark)
}

fn by_shared_text(log: &str, mark: &Rc<str>) -> bool {
    log.contains(mark)
}

fn in_pieces(log: &str) {
    let _pieces = log.splitn(2, 9u16);
}

fn as_a_function(log: &str) -> bool {
    str::contains(log, 4)
}

// `join` puts text between texts

fn joined_numbers() -> String {
    vec![1, 2, 3].join(",")
}

fn joined_slice(depths: &[u32]) -> String {
    depths.join("-")
}

fn joined_chars(letters: Vec<char>) -> String {
    letters.join("")
}

fn joined_flags(flags: &[bool; 2]) -> String {
    flags.join(" ")
}

fn joined_floats(readings: Vec<f64>) -> String {
    readings.join(", ")
}

fn joined_structs(buoys: Vec<Buoy>) -> String {
    buoys.join(", ")
}

fn joined_options(names: Vec<Option<&str>>) -> String {
    names.join("")
}

fn joined_array() -> String {
    [4, 5, 6].join("/")
}

fn joined_through(depths: &Vec<i32>) -> String {
    depths.join(",")
}

fn joined_through_mut(depths: &mut Vec<i32>) -> String {
    depths.join(",")
}

fn joined_pairs(fixes: Vec<(i32, i32)>) -> String {
    fixes.join(";")
}

fn joined_boxed(depths: Box<[i32]>) -> String {
    depths.join(",")
}

fn joined_shared(depths: Rc<Vec<i32>>) -> String {
    depths.join(",")
}

fn joined_rows(rows: Vec<Vec<char>>) -> String {
    rows.join(",")
}

fn joined_lent_rows(rows: &[&[u8]]) -> String {
    rows.join(" ")
}

// `sum` and `product` make a number of numbers of its own type

fn summed_chars(letters: Vec<char>) -> i32 {
    letters.into_iter().sum::<i32>()
}

fn summed_lent_chars(letters: &[char]) -> i32 {
    letters.iter().sum()
}

fn summed_words(words: Vec<&str>) -> usize {
    words.iter().sum()
}

fn multiplied_flags(flags: Vec<bool>) -> u8 {
    flags.into_iter().product()
}

fn summed_texts(lines: Vec<String>) -> String {
    lines.into_iter().sum()
}

fn summed_text(line: &str) -> u32 {
    line.chars().sum()
}

fn summed_structs(buoys: Vec<Buoy>) -> u8 {
    buoys.into_iter().sum()
}

fn summed_pairs(fixes: Vec<(i32, i32)>) -> i32 {
    fixes.into_iter().sum::<i32>()
}

fn summed_into_floats(bytes: Vec<u8>) -> f64 {
    bytes.iter().sum::<f64>()
}

fn summed_into_text(depths: Vec<i32>) -> String {
    depths.iter().sum::<String>()
}

fn multiplied_into_bytes(depths: Vec<i32>) -> u8 {
    depths.iter().product::<u8>()
}

fn summed_some_chars(letters: Vec<Option<char>>) -> Option<i32> {
    letters.into_iter().sum::<Option<i32>>()
}

fn multiplied_ok_flags(flags: Vec<Result<bool, String>>) -> Result<i32, String> {
    flags.into_iter().product()
}

fn multiplied_spans(spans: Vec<Duration>) -> Duration {
    spans.iter().product()
}

fn summed_with_a_let(flags: &[bool]) -> usize {
    let lit: usize = flags.iter().sum();
    lit
}

fn summed_in_passing(line: &str) -> u32 {
    line.len() as u32 + line.chars().sum::<u32>()
}

// what is to be made may be said afterwards, and has to be said somewhere

fn summed_for_later(line: &str) -> u32 {
    let total = line.chars().sum();
    let wanted: u32 = total;
    wanted
}

fn multiplied_into_nothing_said(flags: &[bool]) {
    println!("{}", flags.iter().product());
}

fn main() {}
