// A struct of one number that is marked `#[repr(transparent)]` is that number
// when the program runs. Whatever is done with it has to come out as if it were
// a struct all the same.

use std::any::{type_name, Any, TypeId};
use std::cell::{Cell, RefCell};
use std::collections::{BTreeMap, BTreeSet, HashMap, HashSet};
use std::fmt::{self, Debug, Display};
use std::hash::{Hash, Hasher};
use std::io::{self, Write};
use std::marker::PhantomData;
use std::mem;
use std::num::NonZeroU32;
use std::ops::{Add, AddAssign, Deref, DerefMut, Index, IndexMut, Neg};
use std::rc::Rc;
use std::sync::{Arc, Mutex};

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, PartialOrd, Ord, Hash)]
#[repr(transparent)]
struct Seat(u32);

impl Seat {
    const FIRST: Seat = Seat(1);
    const NONE: Seat = Seat(0);

    fn next(self) -> Seat {
        Seat(self.0 + 1)
    }

    fn shift(&mut self, by: u32) -> &mut Seat {
        self.0 += by;
        self
    }

    fn number(&mut self) -> &mut u32 {
        &mut self.0
    }

    fn replaced(&mut self, with: Seat) -> Seat {
        mem::replace(self, with)
    }
}

impl Display for Seat {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        write!(f, "seat {}", self.0)
    }
}

impl From<u32> for Seat {
    fn from(number: u32) -> Seat {
        Seat(number)
    }
}

// one with a name for its field, and arithmetic of its own
#[derive(Clone, Copy, PartialEq, PartialOrd, Debug)]
#[repr(transparent)]
struct Metres {
    length: f64,
}

impl Add for Metres {
    type Output = Metres;
    fn add(self, other: Metres) -> Metres {
        Metres {
            length: self.length + other.length,
        }
    }
}

impl AddAssign<f64> for Metres {
    fn add_assign(&mut self, more: f64) {
        self.length += more;
    }
}

impl Neg for Metres {
    type Output = Metres;
    fn neg(self) -> Metres {
        Metres {
            length: -self.length,
        }
    }
}

// one that says of what it is the number
#[repr(transparent)]
struct Key<T> {
    at: usize,
    of: PhantomData<T>,
}

impl<T> Key<T> {
    fn new(at: usize) -> Key<T> {
        Key {
            at,
            of: PhantomData,
        }
    }
}

impl<T> Clone for Key<T> {
    fn clone(&self) -> Key<T> {
        *self
    }
}

impl<T> Copy for Key<T> {}

struct Store<T> {
    kept: Vec<T>,
}

impl<T> Store<T> {
    fn put(&mut self, value: T) -> Key<T> {
        self.kept.push(value);
        Key::new(self.kept.len() - 1)
    }
}

impl<T> Index<Key<T>> for Store<T> {
    type Output = T;
    fn index(&self, key: Key<T>) -> &T {
        &self.kept[key.at]
    }
}

impl<T> IndexMut<Key<T>> for Store<T> {
    fn index_mut(&mut self, key: Key<T>) -> &mut T {
        &mut self.kept[key.at]
    }
}

// one in another, and one of whatever it is given
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, PartialOrd, Ord)]
#[repr(transparent)]
struct Booking(Seat);

#[derive(Clone, Debug, PartialEq, Default)]
#[repr(transparent)]
struct Only<T>(T);

impl<T> Only<T> {
    fn swap(&mut self, other: &mut T) {
        mem::swap(&mut self.0, other);
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
#[repr(transparent)]
struct Ticket(NonZeroU32);

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[repr(transparent)]
struct Open(bool);

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
#[repr(transparent)]
struct Grade(char);

// one that is the same as another by a rule of its own
#[derive(Clone, Copy, Debug)]
#[repr(transparent)]
struct Hour(i32);

impl PartialEq for Hour {
    fn eq(&self, other: &Hour) -> bool {
        self.0.rem_euclid(12) == other.0.rem_euclid(12)
    }
}

impl Eq for Hour {}

impl Hash for Hour {
    fn hash<H: Hasher>(&self, state: &mut H) {
        self.0.rem_euclid(12).hash(state);
    }
}

// one that does something when it goes
#[repr(transparent)]
struct Lamp(u8);

impl Drop for Lamp {
    fn drop(&mut self) {
        println!("lamp {} is out", self.0);
    }
}

// what they have in common
trait Worth {
    fn worth(&self) -> i64;
    fn raise(&mut self);
    fn told(&self) -> String {
        format!("worth {}", self.worth())
    }
}

impl Worth for Seat {
    fn worth(&self) -> i64 {
        self.0 as i64 * 10
    }
    fn raise(&mut self) {
        self.0 *= 2;
    }
}

impl Worth for Hour {
    fn worth(&self) -> i64 {
        self.0 as i64
    }
    fn raise(&mut self) {
        *self = Hour(self.0 + 1);
    }
    fn told(&self) -> String {
        format!("{} o'clock", self.0)
    }
}

impl Worth for u32 {
    fn worth(&self) -> i64 {
        -1
    }
    fn raise(&mut self) {
        *self = 0;
    }
}

fn raised<T: Worth>(mut thing: T) -> i64 {
    thing.raise();
    thing.worth()
}

fn raise_all(things: &mut [Box<dyn Worth>]) {
    for thing in things.iter_mut() {
        thing.raise();
    }
}

// one that dereferences, one that goes round, one that is written to
#[derive(Debug, Default)]
#[repr(transparent)]
struct Depth(i64);

impl Deref for Depth {
    type Target = i64;
    fn deref(&self) -> &i64 {
        &self.0
    }
}

impl DerefMut for Depth {
    fn deref_mut(&mut self) -> &mut i64 {
        &mut self.0
    }
}

#[repr(transparent)]
struct Countdown(u8);

impl Iterator for Countdown {
    type Item = Seat;
    fn next(&mut self) -> Option<Seat> {
        self.0 = self.0.checked_sub(1)?;
        Some(Seat(self.0 as u32))
    }
}

#[derive(Default)]
#[repr(transparent)]
struct Written(usize);

impl Write for Written {
    fn write(&mut self, bytes: &[u8]) -> io::Result<usize> {
        self.0 += bytes.len();
        Ok(bytes.len())
    }
    fn flush(&mut self) -> io::Result<()> {
        Ok(())
    }
}

static FRONT: Seat = Seat(7);

#[derive(Clone, Debug, PartialEq)]
struct Row {
    name: &'static str,
    from: Seat,
    to: Seat,
    length: Metres,
}

fn plain() {
    let a = Seat(4);
    let mut b = a;
    b.0 = 9;
    println!("{a} {b} {:?} {:?} {}", a.next(), Seat::default(), a < b);
    b.shift(1).shift(2);
    *b.number() += 30;
    println!("{b:?} {:?} {:?}", b.replaced(Seat::FIRST), b);
    let inside = &mut b.0;
    *inside = 77;
    let whole = &mut b;
    whole.0 += 1;
    *whole = whole.next();
    println!("{b:?} {:#?}", b);
    let Seat(number) = b;
    let Seat(ref mut place) = b;
    *place += number;
    println!("{number} {b} {} {}", Seat::from(3), Into::<Seat>::into(5));

    let mut way = Metres { length: 1.5 } + Metres { length: 2.0 };
    way += 0.25;
    println!("{way:?} {:?} {}", -way, way > Metres { length: 3.5 });
    let Metres { length } = way;
    println!("{length} {:#?}", Metres { ..way });
}

fn matched(seat: Seat) -> &'static str {
    match seat {
        Seat::NONE => "none",
        Seat(1) => "the first",
        Seat(n) if n % 2 == 0 => "even",
        Seat(3..=9) => "low",
        _ => "high",
    }
}

fn in_things() {
    let mut row = Row {
        name: "a",
        from: Seat(1),
        to: Seat(5),
        length: Metres { length: 2.5 },
    };
    let before = row.clone();
    row.from.0 += 1;
    row.to.shift(10);
    let end = &mut row.to;
    end.0 -= 1;
    mem::swap(&mut row.from, &mut row.to);
    println!("{row:?} {} {}", row == before, before.from);

    let mut seats = vec![Seat(5), Seat(2), Seat(9), Seat(2)];
    seats.sort();
    seats.dedup();
    for seat in &mut seats {
        seat.0 *= 3;
    }
    for seat in seats.iter_mut().filter(|seat| seat.0 > 6) {
        *seat = seat.next();
    }
    seats[0].0 = 100;
    seats[1].shift(1);
    println!(
        "{seats:?} {:?} {:?}",
        seats.iter().max(),
        seats.contains(&Seat(28))
    );
    println!(
        "{:?} {:?}",
        seats.binary_search(&Seat(1)),
        seats.iter().map(|s| s.0).sum::<u32>()
    );

    let mut pair = (Seat(1), [Seat(2), Seat(3)]);
    let kept = pair;
    pair.0 .0 = 8;
    pair.1[1].0 = 9;
    println!("{pair:?} {kept:?}");

    let mut maybe = Some(Seat(1));
    if let Some(seat) = &mut maybe {
        seat.0 = 50;
    }
    if let Some(Seat(number)) = maybe.as_mut() {
        *number += 1;
    }
    maybe.as_mut().unwrap().shift(4);
    println!("{maybe:?} {:?} {:?}", maybe.take(), maybe);

    let mut boxed = Box::new(Seat(3));
    boxed.0 += 1;
    boxed.shift(2);
    println!("{boxed} {:?}", *boxed);
}

fn in_tables() {
    let mut names = HashMap::new();
    names.insert(Seat(3), "three");
    names.insert(Seat(4), "four");
    names.insert(Seat(3), "three again");
    println!(
        "{} {:?} {:?}",
        names.len(),
        names.get(&Seat(3)),
        names.get(&Seat(5))
    );

    let mut counts: BTreeMap<&str, Seat> = BTreeMap::new();
    for word in ["a", "b", "a"] {
        counts.entry(word).or_default().0 += 1;
    }
    println!("{counts:?}");

    let hours: HashSet<Hour> = [Hour(1), Hour(13), Hour(2)].into_iter().collect();
    println!(
        "{} {} {}",
        hours.len(),
        hours.contains(&Hour(25)),
        Hour(3) == Hour(15)
    );
    println!("{}", vec![Hour(3), Hour(4)] == vec![Hour(15), Hour(16)]);

    let bookings: BTreeSet<Booking> = [Booking(Seat(4)), Booking(Seat(2))].into();
    println!("{bookings:?}");
    let mut booking = Booking(Seat(6));
    booking.0 .0 += 1;
    booking.0.shift(1);
    println!("{booking:?} {}", booking > Booking(Seat::FIRST));
}

fn of_any_type() {
    let mut words = Store { kept: Vec::new() };
    let first = words.put("one".to_string());
    let second = words.put("two".to_string());
    words[second].push('!');
    let again = second;
    println!("{} {} {}", words[first], words[again], second.at);

    let mut only = Only(5);
    let mut other = 6;
    only.swap(&mut other);
    only.0 += 1;
    println!("{only:?} {other} {}", only == Only(7));
    let mut text = Only("x".to_string());
    text.swap(&mut "yz".to_string());
    text.0.push('.');
    println!("{text:?} {:?} {:?}", Only::<u8>::default(), Only(Only(2.5)));
    let mut nested = Only(Only('a'));
    nested.0 .0 = 'b';
    nested.0.swap(&mut 'c');
    println!("{nested:?}");

    let ticket = Ticket(NonZeroU32::new(12).unwrap());
    println!("{ticket:?} {} {:?}", ticket.0.get(), Some(ticket));
    let mut open = Open(false);
    open.0 = !open.0;
    println!("{open:?} {:?} {}", Grade('b'), Grade('a') < Grade('b'));
}

fn as_what_they_can_do() {
    println!("{} {} {}", raised(Seat(4)), raised(Hour(4)), raised(4u32));
    let mut things: Vec<Box<dyn Worth>> =
        vec![Box::new(Seat(1)), Box::new(Hour(1)), Box::new(1u32)];
    raise_all(&mut things);
    raise_all(&mut things);
    for thing in &things {
        print!("{}; ", thing.told());
    }
    println!();
    let mut seat = Seat(5);
    {
        let lent: &mut dyn Worth = &mut seat;
        lent.raise();
        println!("{}", lent.told());
    }
    println!("{seat}");
    let shared: Rc<dyn Worth> = Rc::new(Hour(9));
    println!("{}", shared.told());
    let shown: [&dyn Display; 2] = [&seat, &5];
    println!("{} {}", shown[0], shown[1]);
    let all: Vec<Box<dyn Any>> = vec![
        Box::new(Seat(2)),
        Box::new(2u32),
        Box::new(Booking(Seat(2))),
    ];
    for one in &all {
        println!(
            "{:?} {:?} {}",
            one.downcast_ref::<Seat>(),
            one.downcast_ref::<u32>(),
            one.is::<Booking>()
        );
    }
    println!("{}", TypeId::of::<Seat>() == TypeId::of::<u32>());
    println!(
        "{} {}",
        type_name::<Seat>().ends_with("Seat"),
        mem::size_of::<Booking>()
    );

    let mut depth = Depth(3);
    *depth += 4;
    println!("{depth:?} {} {}", *depth, depth.pow(2));
    println!("{:?}", Countdown(3).collect::<Vec<_>>());
    let mut count = Countdown(5);
    println!("{:?} {:?} {}", count.next(), count.by_ref().nth(1), count.0);
    let mut written = Written::default();
    write!(written, "{}-{}", 12, "abc").unwrap();
    written.write_all(b"xyz").unwrap();
    writeln!(&mut written).unwrap();
    println!("{}", written.0);
}

fn shared() {
    let cell = Cell::new(Seat(1));
    cell.set(cell.get().next());
    let held = RefCell::new(Seat(10));
    held.borrow_mut().0 += 1;
    held.borrow_mut().shift(5);
    *held.borrow_mut().number() += 1;
    println!("{:?} {:?} {}", cell, held, held.borrow().0);
    let guarded = Arc::new(Mutex::new(Seat(0)));
    let threads: Vec<_> = (0..4)
        .map(|by| {
            let guarded = Arc::clone(&guarded);
            std::thread::spawn(move || guarded.lock().unwrap().shift(by).0)
        })
        .collect();
    for thread in threads {
        thread.join().unwrap();
    }
    println!("{:?} {}", guarded.lock().unwrap(), FRONT);

    let mut seat = Seat(1);
    let mut add = |by: u32| {
        seat.0 += by;
        seat.shift(1);
    };
    add(5);
    add(6);
    println!("{seat}");
    let mut taken = seat;
    let mut apart = move || {
        taken.0 += 1;
        taken
    };
    println!("{} {} {seat} {taken}", apart(), apart());
}

// a row of numbers, seen as a row of seats, and changed as one
fn seen_as_seats(numbers: &mut [u32]) -> &mut [Seat] {
    let (start, count) = (numbers.as_mut_ptr(), numbers.len());
    unsafe { std::slice::from_raw_parts_mut(start.cast::<Seat>(), count) }
}

fn in_memory() {
    let mut numbers = vec![3, 1, 2];
    let seats = seen_as_seats(&mut numbers);
    seats.sort();
    seats[0].0 = 40;
    seats[2].shift(5);
    println!("{seats:?}");
    println!("{numbers:?}");
    let seat: Seat = unsafe { mem::transmute(6u32) };
    let number: u32 = unsafe { mem::transmute(seat.next()) };
    println!("{seat} {number}");
    let mut seat = seat;
    let pointer: *mut Seat = &mut seat;
    unsafe {
        (*pointer).0 += 1;
        *pointer.cast::<u32>() += 1;
        (*pointer).shift(1);
        pointer.write(pointer.read().next());
    }
    println!("{seat}");
    let bytes: [u8; 4] = unsafe { mem::transmute(seat) };
    println!("{}", u32::from_ne_bytes(bytes));
}

fn main() {
    plain();
    for number in [0, 1, 2, 7, 11] {
        print!("{}, ", matched(Seat(number)));
    }
    println!();
    in_things();
    in_tables();
    of_any_type();
    as_what_they_can_do();
    shared();
    in_memory();
    let lamps = vec![Lamp(1), Lamp(2)];
    println!("{}", lamps.iter().map(|lamp| lamp.0).sum::<u8>());
}
