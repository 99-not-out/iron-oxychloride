// What `hash` feeds a hasher is for the type to say, and `DefaultHasher::new()`
// starts the same way every time: so the number that comes out is one that
// rustc gives too.

use std::cmp::{Ordering, Reverse};
use std::collections::hash_map::DefaultHasher;
use std::collections::{BTreeMap, BTreeSet, LinkedList, VecDeque};
use std::ffi::{OsStr, OsString};
use std::hash::{Hash, Hasher};
use std::marker::PhantomData;
use std::path::{Path, PathBuf};
use std::rc::Rc;
use std::sync::Arc;
use std::time::{Duration, SystemTime};

fn number<T: Hash + ?Sized>(value: &T) -> u64 {
    let mut hasher = DefaultHasher::new();
    value.hash(&mut hasher);
    hasher.finish()
}

// The same, in a function that is not told which type it is hashing.
fn unnamed(value: &impl Hash) -> u64 {
    let mut hasher = DefaultHasher::new();
    value.hash(&mut hasher);
    hasher.finish()
}

fn one_after_another(first: impl Hash, second: impl Hash) -> u64 {
    let mut hasher = DefaultHasher::new();
    first.hash(&mut hasher);
    second.hash(&mut hasher);
    hasher.finish()
}

#[derive(Hash)]
struct Berth {
    deck: u8,
    cabin: u32,
    held_by: String,
}

#[derive(Hash)]
struct Knots(i16, bool);

#[derive(Hash)]
struct Becalmed;

#[derive(Hash)]
enum Lamp {
    Masthead,
}

#[derive(Hash)]
enum Signal {
    Flag(u8),
}

#[derive(Hash)]
enum Tide {
    Ebb,
    Flood,
    Slack { minutes: u16, at: String },
    Spring(u8, u8),
}

#[derive(Hash)]
enum Sounding {
    Shoal = 3,
    Deep = 300,
    Dry = -2,
}

#[derive(Hash)]
#[repr(u8)]
enum Bell {
    One = 1,
    Eight = 200,
}

#[derive(Hash)]
#[repr(i16)]
enum Trim {
    ByTheHead = -5,
    ByTheStern = 5,
}

#[derive(Hash)]
#[repr(u32)]
enum Fathoms {
    Few = 1,
    Many = 70000,
}

#[derive(Hash)]
#[repr(i64)]
enum Drift {
    Astern = -1,
    Ahead = 1,
}

#[derive(Hash)]
#[repr(C)]
enum Watch {
    First,
    Middle,
}

#[derive(Hash)]
#[repr(u8)]
enum Ensign {
    Only = 7,
}

#[derive(Hash)]
struct Stowed<T> {
    what: T,
    mark: PhantomData<T>,
}

#[derive(Hash)]
enum Rigging {
    End,
    Splice(Box<Rigging>, Box<Rigging>),
}

#[derive(Hash)]
struct Manifest<'a> {
    master: &'a str,
    nothing: (),
    hatches: [bool; 2],
    bell: Option<Bell>,
    tides: Vec<Tide>,
    trim: (Trim, Fathoms),
    under: Box<Berth>,
    shared: Rc<Knots>,
}

// Written by hand: the letters without their case, and how many there were.
struct Hail(String);

impl Hash for Hail {
    fn hash<H: Hasher>(&self, state: &mut H) {
        for byte in self.0.bytes() {
            state.write_u8(byte.to_ascii_uppercase());
        }
        state.write_usize(self.0.len());
    }
}

// Written by hand, from the hashes of two fields and a number of its own.
struct Bearing {
    degrees: u16,
    from: Hail,
}

impl Hash for Bearing {
    fn hash<H: Hasher>(&self, state: &mut H) {
        (self.degrees % 360, 'b').hash(state);
        self.from.hash(state);
        state.write_i32(-7);
    }
}

fn feed<H: Hasher>(state: &mut H, fathoms: u32) {
    fathoms.hash(state);
    state.write_u8(1);
}

fn numbers() {
    println!("unit {}", number(&()));
    println!("u8 {}", number(&7u8));
    println!("i8 {}", number(&-1i8));
    println!("u16 {}", number(&0x0102u16));
    println!("i16 {}", number(&-2i16));
    println!("u32 {}", number(&0x01020304u32));
    println!("i32 {}", number(&-3i32));
    println!("u64 {}", number(&0x0102030405060708u64));
    println!("u64 at the top {}", number(&u64::MAX));
    println!("i64 {}", number(&-4i64));
    println!("i64 at the bottom {}", number(&i64::MIN));
    println!("u128 {}", number(&0x0102030405060708090a0b0c0d0e0f10u128));
    println!("i128 {}", number(&-5i128));
    println!("usize {}", number(&9usize));
    println!("isize {}", number(&-9isize));
    println!("bool {} {}", number(&true), number(&false));
    println!("char {} {}", number(&'k'), number(&'é'));
}

fn text() {
    println!("str {}", number("keel"));
    println!("empty {}", number(""));
    println!("String {}", number(&String::from("hélice")));
    println!("&str {}", number(&"keel"));
    println!("&&str {}", number(&&"keel"));
    println!("Box<str> {}", number(&Box::<str>::from("keel")));
    println!("Rc<str> {}", number(&Rc::<str>::from("keel")));
    println!("a long one {}", number("the quick grey seal dives under the old stone pier"));
}

fn rows() {
    println!("array of u8 {}", number(&[1u8, 2, 3]));
    println!("array of u16 {}", number(&[1u16, 2]));
    println!("array of str {}", number(&["a", "bc"]));
    println!("array of none {}", number(&[0u8; 0]));
    println!("slice of i32 {}", number(&[1i32, -1][..]));
    println!("slice of bool {}", number(&[true, false][..]));
    println!("slice of char {}", number(&['a', 'b'][..]));
    println!("slice of pairs {}", number(&[(1u8, 2u8), (3, 4)][..]));
    println!("Vec of u8 {}", number(&vec![1u8, 2, 3]));
    println!("Vec of u64 {}", number(&vec![1u64, 2]));
    println!("Vec of String {}", number(&vec![String::from("a"), String::from("bc")]));
    println!("Vec of Vec {}", number(&vec![vec![1u8], vec![]]));
    println!("Vec of none {}", number(&Vec::<u64>::new()));
    println!("VecDeque {}", number(&VecDeque::from(vec![1u8, 2])));
    println!("LinkedList {}", number(&LinkedList::from([1u8, 2])));
}

fn made_of_others() {
    println!("pair {}", number(&(1u8, 2u16)));
    println!("triple {}", number(&(1u8, "x", 'y')));
    println!("one alone {}", number(&(5u32,)));
    println!("pairs in pairs {}", number(&((1u8, 2u8), [3u8; 1], "x")));
    println!("None {}", number(&None::<u8>));
    println!("Some {}", number(&Some(7u8)));
    println!("Some of text {}", number(&Some("a")));
    println!("Some of None {}", number(&Some(None::<u8>)));
    println!("Ok {}", number(&Ok::<u8, String>(1)));
    println!("Err {}", number(&Err::<u8, String>(String::from("e"))));
    println!("Box {}", number(&Box::new(7u16)));
    println!("Rc {}", number(&Rc::new(7u16)));
    println!("Arc {}", number(&Arc::new(7u16)));
    let mut seven = 7u8;
    println!("&mut {}", number(&&mut seven));
}

fn of_the_library() {
    println!("Less {}", number(&Ordering::Less));
    println!("Equal {}", number(&Ordering::Equal));
    println!("Greater {}", number(&Ordering::Greater));
    println!("Some(Less) {}", number(&Some(Ordering::Less)));
    println!("Reverse {}", number(&Reverse(7u32)));
    println!("Duration {}", number(&Duration::new(3, 5)));
    println!("SystemTime {}", number(&(SystemTime::UNIX_EPOCH + Duration::new(3, 5))));
    println!("SystemTime of old {}", number(&(SystemTime::UNIX_EPOCH - Duration::from_millis(2500))));
    println!("a range {}", number(&(1u8..4)));
    println!("a range to its end {}", number(&(1u8..=4)));
    println!("PhantomData {}", number(&PhantomData::<u64>));
    println!("BTreeSet {}", number(&BTreeSet::from([2u8, 1])));
    println!("BTreeMap {}", number(&BTreeMap::from([(2u8, "b"), (1u8, "a")])));
    println!("Path {}", number(Path::new("fore/aft")));
    println!("Path, doubled {}", number(Path::new("fore//aft/")));
    println!("Path, with a dot {}", number(Path::new("fore/./aft")));
    println!("Path from the root {}", number(Path::new("/fore/aft")));
    println!("Path of one {}", number(Path::new("foreaft")));
    println!("Path of none {}", number(Path::new("")));
    println!("Path that goes up {}", number(Path::new("../aft")));
    println!("Path from here {}", number(Path::new("./aft")));
    println!("PathBuf {}", number(&PathBuf::from("fore/aft")));
    println!("OsStr {}", number(OsStr::new("aft")));
    println!("OsString {}", number(&OsString::from("aft")));
}

fn derived() {
    println!("Berth {}", number(&Berth { deck: 1, cabin: 2, held_by: String::from("c") }));
    println!("Knots {}", number(&Knots(-1, true)));
    println!("Becalmed {}", number(&Becalmed));
    println!("Lamp {}", number(&Lamp::Masthead));
    println!("Signal {}", number(&Signal::Flag(9)));
    println!("Ebb {}", number(&Tide::Ebb));
    println!("Flood {}", number(&Tide::Flood));
    println!("Slack {}", number(&Tide::Slack { minutes: 40, at: String::from("noon") }));
    println!("Spring {}", number(&Tide::Spring(1, 2)));
    println!("Shoal {}", number(&Sounding::Shoal));
    println!("Deep {}", number(&Sounding::Deep));
    println!("Dry {}", number(&Sounding::Dry));
    println!("Bell {} {}", number(&Bell::One), number(&Bell::Eight));
    println!("Trim {} {}", number(&Trim::ByTheHead), number(&Trim::ByTheStern));
    println!("Fathoms {} {}", number(&Fathoms::Few), number(&Fathoms::Many));
    println!("Drift {} {}", number(&Drift::Astern), number(&Drift::Ahead));
    println!("Watch {} {}", number(&Watch::First), number(&Watch::Middle));
    println!("Ensign {}", number(&Ensign::Only));
    println!("Stowed {}", number(&Stowed { what: (1u8, 'a'), mark: PhantomData }));
    println!("Stowed text {}", number(&Stowed { what: String::from("rope"), mark: PhantomData }));
    let rigging = Rigging::Splice(Box::new(Rigging::End), Box::new(Rigging::End));
    println!("Rigging {}", number(&rigging));
    let manifest = Manifest {
        master: "Ada",
        nothing: (),
        hatches: [true, false],
        bell: Some(Bell::Eight),
        tides: vec![Tide::Flood, Tide::Spring(3, 4)],
        trim: (Trim::ByTheStern, Fathoms::Many),
        under: Box::new(Berth { deck: 2, cabin: 11, held_by: String::from("mate") }),
        shared: Rc::new(Knots(12, false)),
    };
    println!("Manifest {}", number(&manifest));
    println!("Vec of Tide {}", number(&vec![Tide::Ebb, Tide::Spring(5, 6)]));
    println!("Option of Berth {}", number(&Some(Berth { deck: 0, cabin: 0, held_by: String::new() })));
}

fn by_hand() {
    println!("Hail {}", number(&Hail(String::from("Ahoy"))));
    println!("Hail, shouted {}", number(&Hail(String::from("AHOY"))));
    println!("Bearing {}", number(&Bearing { degrees: 370, from: Hail(String::from("lee")) }));
    println!("Bearings {}", number(&vec![
        Bearing { degrees: 10, from: Hail(String::from("lee")) },
        Bearing { degrees: 190, from: Hail(String::from("weather")) },
    ]));
    println!("a Hail and a Tide {}", number(&(Hail(String::from("oy")), Tide::Flood)));
}

fn the_hasher_itself() {
    let mut hasher = DefaultHasher::new();
    println!("new {}", hasher.finish());
    println!("default {}", DefaultHasher::default().finish());
    hasher.write_u8(1);
    println!("one byte {}", hasher.finish());
    hasher.write(&[2, 3, 4, 5, 6, 7, 8, 9, 10]);
    println!("nine more {} {}", hasher.finish(), hasher.finish());
    hasher.write_u16(0xbeef);
    hasher.write_u32(0xdeadbeef);
    hasher.write_u64(u64::MAX);
    hasher.write_u128(u128::MAX - 1);
    hasher.write_usize(77);
    hasher.write_i8(-1);
    hasher.write_i16(-2);
    hasher.write_i32(-3);
    hasher.write_i64(-4);
    hasher.write_i128(-5);
    hasher.write_isize(-6);
    let kept = hasher.clone();
    hasher.write(&[]);
    println!("of every width {} {}", hasher.finish(), kept.finish());
    hasher.write(b"splice");
    println!("and on {} {}", hasher.finish(), kept.finish());

    let mut fed = DefaultHasher::new();
    feed(&mut fed, 40);
    feed(&mut fed, 41);
    println!("fed {}", fed.finish());

    let mut by_path = DefaultHasher::new();
    Hash::hash(&7u8, &mut by_path);
    <str as Hash>::hash("keel", &mut by_path);
    Hasher::write_u8(&mut by_path, 3);
    println!("by path {}", Hasher::finish(&by_path));

    println!("{:?}", DefaultHasher::new());
    let mut shown = DefaultHasher::new();
    shown.write_u8(9);
    shown.write_u32(0xdeadbeef);
    println!("{:?}", shown);
    shown.write_u64(1);
    println!("{:?}", shown);
    println!("{:#?}", DefaultHasher::default());
}

// A hasher that is handed on: as some hasher or other, as a trait object,
// and as the one that a caller names.
struct Splice(u8, u8);

impl Hash for Splice {
    fn hash<H: Hasher>(&self, state: &mut H) {
        lead_in(state);
        state.write_u8(self.0 ^ self.1);
    }
}

fn lead_in(state: &mut impl Hasher) {
    state.write_u16(0xbeef);
}

fn by_object(mut state: &mut dyn Hasher, fathoms: u32) {
    state.write_u32(fathoms);
    state.write(&[1, 2, 3]);
    Knots(3, false).hash(&mut state);
}

fn finished(state: impl Hasher) -> u64 {
    state.finish()
}

fn of_the_callers<H: Hasher + Default>(berth: &Berth) -> u64 {
    let mut state = H::default();
    berth.hash(&mut state);
    Splice(1, 2).hash(&mut state);
    state.finish()
}

fn started() -> impl Hasher {
    let mut state = DefaultHasher::new();
    state.write_u8(9);
    state
}

fn a_hasher_handed_on() {
    let berth = Berth { deck: 1, cabin: 400, held_by: String::from("bosun") };
    let mut state = DefaultHasher::new();
    lead_in(&mut state);
    berth.hash(&mut state);
    by_object(&mut state, 7);
    Splice(3, 5).hash(&mut state);
    println!("{}", state.finish());
    println!("{}", finished(state.clone()));
    println!("{}", of_the_callers::<DefaultHasher>(&berth));
    let mut begun = started();
    berth.cabin.hash(&mut begun);
    Splice(8, 1).hash(&mut begun);
    begun.write_i8(-1);
    println!("{}", begun.finish());
    let mut boxed: Box<dyn Hasher> = Box::new(DefaultHasher::new());
    boxed.write_u64(11);
    berth.held_by.hash(&mut boxed);
    Splice(2, 2).hash(&mut boxed);
    println!("{}", boxed.finish());
    let mut twice = DefaultHasher::new();
    let lent = &mut twice;
    'x'.hash(lent);
    Tide::Ebb.hash(lent);
    println!("{}", twice.finish());
}

fn where_the_type_is_not_said() {
    println!("u8 {}", unnamed(&200u8));
    println!("i16 {}", unnamed(&-2i16));
    println!("u32 {}", unnamed(&70000u32));
    println!("i64 {}", unnamed(&-9i64));
    println!("usize {}", unnamed(&12usize));
    println!("u128 {}", unnamed(&(1u128 << 100)));
    println!("bool {}", unnamed(&true));
    println!("char {}", unnamed(&'q'));
    println!("unit {}", unnamed(&()));
    println!("str {}", unnamed(&"lee"));
    println!("String {}", unnamed(&String::from("lee")));
    println!("a tuple {}", unnamed(&(3u8, "x", false)));
    println!("an array {}", unnamed(&[1u16, 2]));
    println!("a Vec {}", unnamed(&vec![1u32, 2]));
    println!("an Option {} {}", unnamed(&Some(9u8)), unnamed(&None::<u8>));
    let refused: Result<u8, &str> = Err("no");
    println!("a Result {}", unnamed(&refused));
    println!("a Box {}", unnamed(&Box::new(4i8)));
    println!("an Rc {}", unnamed(&Rc::new(Knots(4, true))));
    println!("a reference {}", unnamed(&&5u16));
    println!("a BTreeSet {}", unnamed(&BTreeSet::from([2u8, 1])));
    println!("a BTreeMap {}", unnamed(&BTreeMap::from([(2u8, "b"), (1, "a")])));
    println!("a VecDeque {}", unnamed(&VecDeque::from([7u8, 8])));
    println!("a PathBuf {}", unnamed(&PathBuf::from("a/b")));
    println!("a Duration {}", unnamed(&Duration::new(3, 5)));
    println!("a SystemTime {}", unnamed(&(SystemTime::UNIX_EPOCH + Duration::new(3, 5))));
    println!("an Ordering {}", unnamed(&Ordering::Less));
    println!("a derived struct {}", unnamed(&Berth { deck: 2, cabin: 14, held_by: String::from("mate") }));
    println!("a derived enum {} {}", unnamed(&Tide::Flood), unnamed(&Tide::Spring(1, 2)));
    println!("with a repr {} {}", unnamed(&Bell::Eight), unnamed(&Trim::ByTheHead));
    println!("of one variant {}", unnamed(&Lamp::Masthead));
    println!("generic {}", unnamed(&Stowed { what: 7u16, mark: PhantomData }));
    println!("by hand {}", unnamed(&Hail(String::from("Ahoy"))));
    println!("a Vec of them {}", unnamed(&vec![Tide::Ebb, Tide::Slack { minutes: 5, at: String::from("bar") }]));
    println!("two {}", one_after_another(Bell::One, "x"));
    let mut tally = 6u8;
    println!("a place {}", unnamed(&mut tally));
    println!("the same as when it is said {}", unnamed(&(1u8, 'a')) == number(&(1u8, 'a')));
}

fn main() {
    numbers();
    text();
    rows();
    made_of_others();
    of_the_library();
    derived();
    by_hand();
    the_hasher_itself();
    where_the_type_is_not_said();
    a_hasher_handed_on();
}
