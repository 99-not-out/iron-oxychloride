// A RefCell counts who has borrowed what it holds, as the program runs: any
// number may look at once, or one may change it. `borrow()` and
// `borrow_mut()` give a guard, a Ref or a RefMut, and the borrow lasts as
// long as the guard does: to the end of the statement that made it, if it was
// given no name, and to the end of the block, or to a `drop`, if it was.
// `lends` asks a cell what it would still lend, and so shows where each guard
// ends.

use std::cell::{Ref, RefCell, RefMut};
use std::error::Error;
use std::rc::Rc;

#[derive(Debug)]
struct Station {
    name: String,
    readings: Vec<u32>,
}

// What the cell would lend just now.
fn lends<T>(cell: &RefCell<T>) -> &'static str {
    let look = cell.try_borrow().is_ok();
    let change = cell.try_borrow_mut().is_ok();
    match (look, change) {
        (true, true) => "anything",
        (true, false) => "a look",
        _ => "nothing",
    }
}

fn sum(readings: &Vec<u32>) -> u32 {
    readings.iter().sum()
}

fn double(readings: &mut Vec<u32>) {
    for reading in readings.iter_mut() {
        *reading *= 2;
    }
}

fn above(level: &u32, mark: u32) -> bool {
    *level > mark
}

fn raise(level: &mut u32) {
    *level += 100;
}

fn with_names(gauge: &RefCell<Vec<u32>>) {
    println!("guards with names");
    {
        let first = gauge.borrow();
        let second = gauge.borrow();
        println!("  two looking: {} ({} and {} readings)", lends(gauge), first.len(), second.len());
        drop(first);
        println!("  one looking: {}", lends(gauge));
    }
    println!("  the block is over: {}", lends(gauge));
    {
        let mut writer = gauge.borrow_mut();
        writer.push(7);
        println!("  one changing: {}", lends(gauge));
        drop(writer);
        println!("  dropped: {}", lends(gauge));
    }
    let taken = gauge.borrow();
    let kept = taken;
    println!("  handed on: {}, {} readings", lends(gauge), kept.len());
}

fn without_names(gauge: &RefCell<Vec<u32>>) {
    println!("guards without");
    println!("  within the statement: {} readings, {}", gauge.borrow().len(), lends(gauge));
    println!("  after it: {}", lends(gauge));
    gauge.borrow_mut().push(9);
    println!("  after a change: {} {:?}", lends(gauge), gauge);
    let count = gauge.borrow().len();
    println!("  after a let: {} {}", count, lends(gauge));
    // the first of these is still there when the second is asked for
    println!("  two in one statement: {} {}", gauge.try_borrow().is_ok(), gauge.try_borrow_mut().is_ok());
    let highest = *gauge.borrow().iter().max().unwrap();
    let total: u32 = gauge.borrow().iter().sum();
    println!("  {} {} {}", highest, total, lends(gauge));
}

fn in_conditions(gauge: &RefCell<Vec<u32>>) {
    println!("guards in conditions");
    if gauge.borrow().len() > 1 {
        println!("  in an if: {}", lends(gauge));
    }
    if gauge.borrow().is_empty() {
        println!("  empty");
    } else {
        println!("  in its else: {}", lends(gauge));
    }
    if gauge.borrow().len() > 90 {
        println!("  crowded");
    } else if gauge.borrow().len() > 1 {
        println!("  in an else if: {}", lends(gauge));
    } else {
        println!("  empty");
    }
    let mut turns = 0;
    while gauge.borrow().len() > turns {
        if turns == 0 {
            println!("  in a while: {}", lends(gauge));
        }
        turns += 1;
    }
    match gauge.borrow().len() {
        0 => println!("  empty"),
        _ => println!("  in a match: {}", lends(gauge)),
    }
    println!("  after the match: {}", lends(gauge));
    if let Some(first) = gauge.borrow().first() {
        println!("  in an if let: {} {}", first, lends(gauge));
    } else {
        println!("  empty");
    }
    println!("  after the if let: {}", lends(gauge));
    for reading in gauge.borrow().iter() {
        println!("  in a for: {} {}", reading, lends(gauge));
    }
    println!("  after the for: {}", lends(gauge));
    while let Some(last) = gauge.borrow_mut().pop() {
        println!("  in a while let: {} {}", last, lends(gauge));
        if last < 9 {
            break;
        }
    }
    println!("  after the while let: {} {:?}", lends(gauge), gauge);
    let quiet = gauge.borrow().len() < 2 && gauge.borrow_mut().pop().is_some();
    println!("  after an and: {} {} {:?}", quiet, lends(gauge), gauge);
}

fn out_of_a_block(gauge: &RefCell<Vec<u32>>) -> usize {
    let highest = {
        let readings = gauge.borrow();
        readings.iter().copied().max().unwrap_or(0)
    };
    println!("  after a block: {} {}", highest, lends(gauge));
    let looking = gauge.borrow();
    if looking.len() > 100 {
        return 0;
    }
    for reading in looking.iter() {
        if *reading > 3 {
            return *reading as usize;
        }
    }
    looking.len()
}

struct Reading<'a> {
    all: Ref<'a, Vec<u32>>,
    at: usize,
}

fn latest(gauge: &RefCell<Vec<u32>>) -> Ref<'_, Vec<u32>> {
    gauge.borrow()
}

fn to_change(gauge: &RefCell<Vec<u32>>) -> RefMut<'_, Vec<u32>> {
    gauge.borrow_mut()
}

fn longest(page: &Ref<'_, Vec<u32>>) -> usize {
    page.len()
}

fn appended(page: &mut RefMut<'_, Vec<u32>>, reading: u32) -> usize {
    page.push(reading);
    page.len()
}

fn from_functions(gauge: &RefCell<Vec<u32>>) {
    println!("guards from functions");
    gauge.borrow_mut().push(4);
    let reached = out_of_a_block(gauge);
    println!("  after the function: {} {}", reached, lends(gauge));
    let held = latest(gauge);
    println!("  given back by one: {} readings, {}", held.len(), lends(gauge));
    drop(held);
    to_change(gauge).push(3);
    println!("  and to change it through: {:?} {}", latest(gauge), lends(gauge));
    println!("  {}", lends(gauge));
    let reading = Reading { all: gauge.borrow(), at: 1 };
    println!("  kept in a struct: {} {}", reading.all[reading.at], lends(gauge));
    drop(reading);
    println!("  and let go: {}", lends(gauge));
    let several = vec![gauge.borrow(), latest(gauge)];
    println!("  kept in a vector: {} {}", several.len(), lends(gauge));
    drop(several);
    let held = gauge.borrow();
    let count = move || held.len();
    println!("  taken by a closure: {} {}", count(), lends(gauge));
    drop(count);
    println!("  and let go: {}", lends(gauge));
    let other = RefCell::new(vec![8]);
    let mut looking = gauge.borrow();
    println!("  looking: {} {}", looking.len(), lends(gauge));
    looking = other.borrow();
    println!("  given another: {} {} {}", looking.len(), lends(gauge), lends(&other));
    let page = gauge.borrow();
    println!("  lent on as it is: {} {}", longest(&page), lends(gauge));
    drop(page);
    let mut page = gauge.borrow_mut();
    println!("  and to change through: {} {}", appended(&mut page, 3), lends(gauge));
    drop(page);
    let read = longest(&gauge.borrow());
    println!("  with no name: {} {} {}", read, appended(&mut gauge.borrow_mut(), 4), lends(gauge));
    gauge.borrow_mut().truncate(4);
}

// The cell is asked what it lends at the moment one of these goes.
struct Watcher<'a>(&'a RefCell<Vec<u32>>, &'static str);

impl Drop for Watcher<'_> {
    fn drop(&mut self) {
        println!("  {} goes: {}", self.1, lends(self.0));
    }
}

fn pair(first: usize, second: usize) -> (usize, usize) {
    (first, second)
}

fn where_bodies_end(gauge: &RefCell<Vec<u32>>) {
    println!("where a body ends");
    // the body of a loop is over at each turn, and what its last line borrowed with it
    for reading in [1, 2] {
        gauge.borrow_mut().push(reading)
    }
    let mut turns = 0;
    while turns < 2 {
        turns += 1;
        gauge.borrow_mut().push(turns * 10)
    }
    loop {
        if gauge.borrow().len() > 9 {
            break;
        }
        gauge.borrow_mut().push(0)
    }
    println!("  {:?} {}", gauge, lends(gauge));
    // each side of an `&&` or an `||` is over before the next is begun
    let both = gauge.borrow().len() > 2 && gauge.borrow_mut().pop().is_some();
    let either = gauge.borrow().is_empty() || gauge.borrow_mut().pop().is_some();
    println!("  {} {} {:?}", both, either, gauge);
    if gauge.borrow().len() > 2 && gauge.borrow_mut().pop() == Some(20) {
        println!("  and in an if: {:?}", gauge);
    }
    // and the last side before what follows the whole of it
    let after = pair((gauge.borrow().len() > 90 || gauge.borrow_mut().len() > 1) as usize, gauge.borrow_mut().len());
    let again = pair((gauge.borrow().len() > 1 && gauge.borrow_mut().len() > 90) as usize, gauge.borrow_mut().len());
    println!("  {:?} {:?}", after, again);
    // so is what an arm asks, before its own body or the next arm
    for wanted in [10, 6, 10] {
        match wanted {
            n if gauge.borrow().contains(&n) => gauge.borrow_mut().retain(|reading| *reading != n),
            n => gauge.borrow_mut().push(n),
        }
    }
    println!("  {:?}", gauge);
    let quiet = matches!(turns, n if gauge.borrow().len() > n as usize) && gauge.try_borrow_mut().is_ok();
    println!("  {}", quiet);
    // and the body of an if, of an else and of an arm, where there is more to the statement
    let sizes = pair(if turns == 2 { gauge.borrow().len() } else { 0 }, gauge.borrow_mut().len());
    let more = pair(if turns == 0 { 0 } else { gauge.borrow().len() }, gauge.borrow_mut().len());
    let arms = pair(
        match turns {
            2 => gauge.borrow().len(),
            _ => 0,
        },
        gauge.borrow_mut().len(),
    );
    let lets = pair(if let Some(first) = Some(turns) { gauge.borrow().len() + first as usize } else { 0 }, gauge.borrow_mut().len());
    println!("  {:?} {:?} {:?} {:?}", sizes, more, arms, lets);
    // a block that is the body of nothing keeps what its last line borrowed until the statement is over
    let kept = pair({ gauge.borrow().len() }, gauge.try_borrow_mut().is_ok() as usize);
    println!("  {:?} {}", kept, lends(gauge));
}

// What the last line of a function borrows is still borrowed when its variables go.
fn last_line(gauge: &RefCell<Vec<u32>>) -> usize {
    let _watcher = Watcher(gauge, "the watcher");
    gauge.borrow().len()
}

// But not what the body of an `if` borrows, though the `if` is the last line.
fn last_line_in_an_if(gauge: &RefCell<Vec<u32>>, wanted: bool) {
    let _watcher = Watcher(gauge, "the watcher over an if");
    if wanted {
        gauge.borrow_mut().push(5)
    }
}

fn last_line_in_an_else(gauge: &RefCell<Vec<u32>>, perhaps: Option<u32>) {
    let _watcher = Watcher(gauge, "the watcher over an if let");
    if let Some(reading) = perhaps {
        gauge.borrow_mut().push(reading)
    } else {
        gauge.borrow_mut().push(0)
    }
}

fn in_a_block(gauge: &RefCell<Vec<u32>>) -> usize {
    let length = {
        let _watcher = Watcher(gauge, "the watcher in a block");
        gauge.borrow().len()
    };
    println!("  the block is over: {}", lends(gauge));
    length
}

fn through_a_guard() {
    println!("through a guard");
    let station = RefCell::new(Station { name: String::from("Skerry"), readings: vec![4] });
    station.borrow_mut().readings.push(6);
    station.borrow_mut().name.push_str(" Light");
    {
        let mut log = station.borrow_mut();
        log.readings[0] += 1;
        log.name = log.name.to_uppercase();
        println!("  {} {:?} {}", log.name, log.readings, lends(&station));
    }
    println!("  {:?}", station);
    println!("  {} {}", station.borrow().name.len(), station.borrow().readings[1]);
    println!("  {}", sum(&station.borrow().readings));
    double(&mut station.borrow_mut().readings);
    println!("  {:?}", station.borrow().readings);

    let gauge = RefCell::new(vec![1, 2]);
    println!("  {}", sum(&gauge.borrow()));
    double(&mut gauge.borrow_mut());
    let mut writer = gauge.borrow_mut();
    writer[0] = 20;
    double(&mut writer);
    *writer = vec![writer.len() as u32, writer[0], writer[1]];
    drop(writer);
    println!("  {:?} {}", gauge.borrow(), gauge.borrow()[2]);

    let level = RefCell::new(10u32);
    *level.borrow_mut() += 5;
    {
        let mut n = level.borrow_mut();
        *n *= 2;
        *n -= 1;
        raise(&mut n);
    }
    raise(&mut level.borrow_mut());
    let seen = *level.borrow();
    println!("  {} {} {}", seen, *level.borrow() + 1, level.borrow());
    let over = above(&level.borrow(), 3);
    let under = above(&level.borrow_mut(), 90);
    println!("  {} {} {}", over, under, lends(&level));
    println!("  {:?} {:?} {} {}", seen.cmp(&level.borrow()), (seen + 1).cmp(&level.borrow()), seen.eq(&level.borrow()), seen.ne(&level.borrow()));
    let squared = level.borrow().pow(2);
    let most = level.borrow_mut().max(40);
    println!("  {} {} {}", squared, most, lends(&level));

    // a method that changes what it is called on, where that is not a heap object
    let slot: RefCell<Option<String>> = RefCell::new(None);
    let old = slot.borrow_mut().replace(String::from("ebb"));
    println!("  {:?} {:?}", old, slot);
    slot.borrow_mut().get_or_insert(String::from("unused")).push_str(" tide");
    let taken = slot.borrow_mut().take();
    println!("  {:?} {:?} {}", taken, slot, lends(&slot));
    {
        let mut held = slot.borrow_mut();
        *held = Some(String::from("flood"));
        let was = held.take();
        println!("  {:?} {:?}", was, held);
        held.insert(String::from("slack"));
    }
    println!("  {:?}", slot);

    // and a method that changes the text it is called on borrows it the once
    let hail = RefCell::new(String::from("Ahoy"));
    hail.borrow_mut().make_ascii_uppercase();
    println!("  {} {}", hail.borrow(), lends(&hail));
    hail.borrow_mut().make_ascii_lowercase();
    println!("  {:?} {}", hail, lends(&hail));

    let words = RefCell::new(String::from("fair"));
    words.borrow_mut().push_str(" and dry");
    let length = words.borrow().len();
    let shout = words.borrow().to_uppercase();
    println!("  {} {} {} {}", words.borrow(), length, shout, words.borrow().starts_with("fair"));
    let copy: String = words.borrow().clone();
    let same = *words.borrow() == copy;
    println!("  {} {}", copy, same);
}

fn owners(wind: &Rc<String>) -> usize {
    Rc::strong_count(wind)
}

fn veer(wind: &mut Rc<String>, to: &Rc<String>) {
    *wind = Rc::clone(to);
}

// A cell that holds a pointer: `*guard = ...` puts another pointer in the
// cell, whatever may be done through the pointer itself. And a reference to
// the guard does where one to the pointer is wanted, not to what that points at.
fn pointers_in_cells() {
    println!("pointers in cells");
    let north = Rc::new(String::from("north"));
    let south = Rc::new(String::from("south"));
    let wind = RefCell::new(Rc::clone(&north));
    println!("  {} {} {}", wind.borrow(), Rc::strong_count(&north), Rc::strong_count(&south));
    *wind.borrow_mut() = Rc::clone(&south);
    println!("  {} {} {}", wind.borrow(), Rc::strong_count(&north), Rc::strong_count(&south));
    {
        let mut vane = wind.borrow_mut();
        *vane = Rc::clone(&north);
        println!("  {} {} {} {}", vane, vane.len(), Rc::strong_count(&north), Rc::strong_count(&south));
    }
    let backed = Rc::clone(&wind.borrow());
    println!("  {} {} {}", backed, Rc::strong_count(&north), lends(&wind));
    let read = owners(&wind.borrow());
    println!("  {} {}", read, owners(&wind.borrow_mut()));
    veer(&mut wind.borrow_mut(), &south);
    println!("  {} {} {}", wind.borrow(), Rc::strong_count(&north), Rc::strong_count(&south));
    {
        let mut vane = wind.borrow_mut();
        veer(&mut vane, &north);
        println!("  {} {} {}", vane, owners(&vane), Rc::strong_count(&south));
    }

    let word = RefCell::new("calm");
    *word.borrow_mut() = "gale";
    let mut said = word.borrow_mut();
    let before = *said;
    *said = "storm";
    println!("  {} {} {}", before, said, said.len());
    drop(said);
    println!("  {}", word.borrow());

    let boxed = RefCell::new(Box::new(3u32));
    *boxed.borrow_mut() = Box::new(8);
    **boxed.borrow_mut() += 1;
    println!("  {} {:?}", boxed.borrow(), boxed);

    let perhaps: RefCell<Option<Rc<String>>> = RefCell::new(None);
    *perhaps.borrow_mut() = Some(Rc::clone(&south));
    println!("  {:?} {}", perhaps.borrow(), Rc::strong_count(&south));
    *perhaps.borrow_mut() = None;
    println!("  {:?} {}", perhaps.borrow(), Rc::strong_count(&south));

    let mut crate_of = Box::new(Rc::clone(&north));
    *crate_of = Rc::clone(&south);
    println!("  {} {} {}", crate_of, Rc::strong_count(&north), Rc::strong_count(&south));
    let mut each = [Rc::clone(&north), Rc::clone(&south)];
    for one in each.iter_mut() {
        *one = Rc::clone(&north);
    }
    println!("  {} {} {} {}", each[0], each[1], Rc::strong_count(&north), Rc::strong_count(&south));
}

fn shared_cells() {
    println!("shared cells");
    let shared = Rc::new(RefCell::new(vec![1u32]));
    let other = Rc::clone(&shared);
    other.borrow_mut().push(2);
    let reader = shared.borrow();
    println!("  {} readings, {}, {} holders", reader.len(), lends(&other), Rc::strong_count(&shared));
    drop(reader);
    println!("  {}", lends(&shared));
    let stations = vec![Rc::clone(&shared), Rc::clone(&shared)];
    for station in &stations {
        station.borrow_mut().push(3);
    }
    println!("  {:?} {}", shared.borrow(), lends(&shared));
    let mark = Rc::new(12u32);
    println!("  {} {}", above(&mark, 4), above(&Rc::clone(&mark), 40));
}

struct Seen<'a> {
    name: &'a String,
    at: usize,
}

struct Sighted<'a>(&'a String);

// A `let` that is given a reference to something made for it keeps that thing
// until the end of the block. What was only made on the way there goes at the
// end of the `let`, as it does anywhere else.
fn kept_by_a_let(station: &RefCell<Station>) {
    println!("kept by a let");
    {
        let whole = &station.borrow();
        println!("  the guard: {} {}", whole.name, lends(station));
    }
    {
        let whole = &*station.borrow();
        println!("  what it lends: {} {}", whole.name, lends(station));
    }
    {
        let name = &station.borrow().name;
        println!("  a field: {} {}", name, lends(station));
    }
    {
        let reading = &station.borrow().readings[1];
        println!("  an element: {} {}", reading, lends(station));
    }
    {
        let some = &station.borrow().readings[..1];
        println!("  a slice: {:?} {}", some, lends(station));
    }
    {
        let twice = &&station.borrow().name;
        println!("  a reference to a reference: {} {}", twice, lends(station));
    }
    {
        let whole = &mut station.borrow_mut();
        whole.readings.push(5);
        println!("  to change: {} {}", whole.readings.len(), lends(station));
    }
    {
        let whole: &Station = &station.borrow();
        println!("  a guard lent as what it lends: {} {}", whole.name, lends(station));
    }
    {
        let _ = &station.borrow();
        println!("  given to nothing: {}", lends(station));
    }
    // inside what the `let` is given
    {
        let both = (&station.borrow().name, 1);
        println!("  in a tuple: {} {}", both.0, lends(station));
    }
    {
        let nested = ((&station.borrow().name, 1), 2);
        println!("  in a tuple in a tuple: {} {}", (nested.0).0, lends(station));
    }
    {
        let row = [&station.borrow().name, &station.borrow().name];
        println!("  in an array: {} {}", row[1], lends(station));
    }
    {
        let seen = Seen { name: &station.borrow().name, at: 2 };
        println!("  in a struct: {} {} {}", seen.name, seen.at, lends(station));
    }
    {
        let sighted = Sighted(&station.borrow().name);
        println!("  in a tuple struct: {} {}", sighted.0, lends(station));
    }
    {
        let perhaps = Some(&station.borrow().name);
        println!("  in a Some: {:?} {}", perhaps, lends(station));
    }
    {
        let (name, count) = (&station.borrow().name, station.borrow().readings.len());
        println!("  taken apart: {} {} {}", name, count, lends(station));
    }
    {
        let Seen { name, at } = Seen { name: &station.borrow().name, at: 1 };
        println!("  a struct taken apart: {} {} {}", name, at, lends(station));
    }
    // at the end of what the `let` is given
    {
        let inner = {
            let at = 1;
            &station.borrow().readings[at]
        };
        println!("  the last line of a block: {} {}", inner, lends(station));
    }
    {
        let fair = station.borrow().readings.len() > 1;
        let chosen = if fair { &station.borrow().name } else { &station.borrow().name };
        println!("  out of an if: {} {}", chosen, lends(station));
    }
    {
        let chosen = if let Some(_first) = station.borrow().readings.first() {
            &station.borrow().readings[0]
        } else {
            &station.borrow().readings[1]
        };
        println!("  out of an if let: {} {}", chosen, lends(station));
    }
    {
        let chosen = match station.borrow().readings.len() {
            0 => &station.borrow().name,
            _ => &station.borrow().name,
        };
        println!("  out of a match: {} {}", chosen, lends(station));
    }
    {
        let calm = station.borrow().readings.len() > 90;
        let chosen = if calm { &station.borrow().name } else { &station.borrow().name };
        println!("  out of the else of an if: {} {}", chosen, lends(station));
    }
    {
        let chosen = if let Some(_far) = station.borrow().readings.get(90) {
            &station.borrow().readings[0]
        } else {
            &station.borrow().readings[1]
        };
        println!("  out of the else of an if let: {} {}", chosen, lends(station));
    }
    // made on the way, and not kept
    {
        let length = &station.borrow().name.len();
        println!("  what a method gave: {} {}", length, lends(station));
    }
    {
        let copy = &station.borrow().name.clone();
        println!("  a clone: {} {}", copy, lends(station));
    }
    {
        let count = &mut station.borrow().readings.len();
        *count += 1;
        println!("  a count: {} {}", count, lends(station));
    }
    {
        let lengths = Some(&station.borrow().name).map(|name| name.len());
        println!("  given to a method: {:?} {}", lengths, lends(station));
    }
    println!("  {}", lends(station));
}

// A borrow that was refused is an error like any other.
fn peek(cell: &RefCell<Vec<u32>>) -> Result<usize, Box<dyn Error>> {
    let looking = cell.try_borrow()?;
    Ok(looking.len())
}

fn said_of_them() {
    println!("what is said of them");
    let cell = RefCell::new(vec![1u32]);
    println!("  {:?}", cell);
    let looking = cell.borrow();
    println!("  {:?} {:?}", cell, looking);
    println!("  {:?}", cell.try_borrow_mut());
    println!("  {}", cell.try_borrow_mut().unwrap_err());
    drop(looking);
    let changing = cell.borrow_mut();
    println!("  {:?} {:?}", cell, changing);
    println!("  {:?}", cell.try_borrow());
    println!("  {}", cell.try_borrow().unwrap_err());
    drop(changing);
    println!("  {:?}", cell.try_borrow());
    match cell.try_borrow_mut() {
        Ok(mut writer) => writer.push(2),
        Err(_) => println!("  busy"),
    }
    if let Ok(reader) = cell.try_borrow() {
        println!("  {} {}", reader.len(), lends(&cell));
    }
    {
        let read: Ref<Vec<u32>> = cell.try_borrow().unwrap();
        let also: Result<Ref<Vec<u32>>, _> = cell.try_borrow();
        println!("  {} {} {}", read.len(), also.is_ok(), lends(&cell));
    }
    {
        let mut write: RefMut<Vec<u32>> = cell.try_borrow_mut().unwrap();
        write.push(3);
        println!("  {} {}", write.len(), lends(&cell));
    }
    println!("  {:?} {}", cell, lends(&cell));
    println!("  {:?}", peek(&cell).ok());
    let changing = cell.borrow_mut();
    match peek(&cell) {
        Ok(length) => println!("  {}", length),
        Err(error) => println!("  no look: {}", error),
    }
    drop(changing);
}

fn main() {
    let gauge = RefCell::new(vec![5, 3]);
    with_names(&gauge);
    println!("  the function is over: {}", lends(&gauge));
    without_names(&gauge);
    in_conditions(&gauge);
    from_functions(&gauge);
    where_bodies_end(&gauge);
    println!("  {} {}", last_line(&gauge), lends(&gauge));
    println!("  {} {}", in_a_block(&gauge), lends(&gauge));
    last_line_in_an_if(&gauge, true);
    last_line_in_an_else(&gauge, Some(6));
    last_line_in_an_else(&gauge, None);
    println!("  {:?} {}", gauge, lends(&gauge));
    through_a_guard();
    pointers_in_cells();
    kept_by_a_let(&RefCell::new(Station { name: String::from("Fastnet"), readings: vec![4, 6] }));
    shared_cells();
    said_of_them();
}
