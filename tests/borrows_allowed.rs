// Programs that a careless borrow checker would turn away, and that Rust
// compiles: a loan lasts until it is last used and no longer, a method's
// arguments are worked out before its receiver is lent to it, one part of a
// value can be lent while another is written to, and so on.

use std::cell::RefCell;
use std::collections::HashMap;
use std::rc::Rc;

struct Ledger {
    entries: Vec<u32>,
    names: Vec<String>,
    label: String,
    next: u32,
    total: u32,
}

impl Ledger {
    fn peek(&self) -> u32 {
        self.next
    }

    fn record(&mut self) {
        self.entries.push(self.next);
        self.entries.push(self.peek());
        self.next += 1;
        self.total += self.entries.len() as u32;
        self.names.push(self.label.clone());
        let count = &mut self.total;
        let names = &self.names;
        *count += names.len() as u32;
    }
}

enum Lamp {
    Off,
    On(u32),
}

struct View<'a> {
    text: &'a str,
}

fn brighten(lamp: &mut Lamp) {
    match lamp {
        Lamp::On(level) => *level += 1,
        Lamp::Off => *lamp = Lamp::On(1),
    }
}

fn level_of(lamp: &Lamp) -> u32 {
    match lamp {
        Lamp::On(level) => *level,
        Lamp::Off => 0,
    }
}

fn push_len(v: &mut Vec<usize>) {
    v.push(v.len());
}

fn push_this(v: &mut Vec<usize>, n: usize) {
    v.push(n);
}

fn handed_on(v: &mut Vec<usize>) {
    push_len(v);
    push_len(v);
    push_this(v, v.len());
    let first = &v[0];
    println!("handed on: {} {}", first, v.len());
}

fn one_after_the_other() {
    let mut kiln = vec![3u32];
    let front = &mut kiln;
    front.push(4);
    let back = &mut kiln;
    back.push(5);
    let seen = &kiln;
    println!("one after the other: {:?} {}", seen, seen.len());
    kiln.push(6);
}

fn its_own_length() {
    let mut pots = vec![10usize];
    pots.push(pots.len());
    pots.push(pots[0]);
    let n = pots.len();
    pots[n - 1] = 5;
    pots[0] = pots[1];
    pots[1] += pots[2];
    let held = pots[0];
    pots[0] = pots[2];
    pots[2] = held;
    println!("its own length: {:?}", pots);
}

fn the_first_pushed_again() {
    let mut pots = vec![7u32, 8];
    if let Some(first) = pots.first() {
        pots.push(*first);
    }
    if let Some(last) = pots.last_mut() {
        *last += 1;
    }
    pots.push(1);
    let first = pots.first().cloned();
    pots.push(2);
    println!("the first pushed again: {:?} {:?}", pots, first);
}

fn popped_and_pushed() {
    let mut stack = vec![3u32];
    let mut turns = 0;
    while let Some(top) = stack.pop() {
        if top > 0 {
            stack.push(top - 1);
        }
        turns += 1;
    }
    println!("popped and pushed: {}", turns);
}

fn parts_apart() {
    let mut scale = (1u32, 2u32);
    let left = &mut scale.0;
    let right = &mut scale.1;
    *left += 10;
    *right += 20;
    println!("parts apart: {:?}", scale);
    let mut ledger = Ledger {
        entries: vec![],
        names: vec![],
        label: String::from("till"),
        next: 1,
        total: 0,
    };
    let entries = &mut ledger.entries;
    let label = &ledger.label;
    entries.push(label.len() as u32);
    ledger.record();
    ledger.record();
    println!(
        "parts apart: {:?} {:?} {} {}",
        ledger.entries, ledger.names, ledger.next, ledger.total
    );
}

fn lent_on() {
    let mut pots = vec![1u32];
    let whole = &mut pots;
    let again = &mut *whole;
    again.push(2);
    whole.push(3);
    let read = &*whole;
    println!("lent on: {:?}", read);
}

fn a_cursor_moved_on<'a>(mut at: &'a mut Vec<u32>, other: &'a mut Vec<u32>) {
    let first = &at[0];
    println!("a cursor moved on: {}", first);
    at = other;
    at.push(9);
    println!("a cursor moved on: {:?}", at);
}

fn through_a_reference_that_reads() {
    let mut word: &str = "  ash  ";
    let trimmed = word.trim();
    word = "oak";
    println!("through a reference that reads: {} {}", trimmed, word);
    let x = 1;
    let y = 2;
    let mut r = &x;
    let rr = &mut r;
    let seen: &i32 = &**rr;
    r = &y;
    println!("through a reference that reads: {} {}", seen, r);
}

fn a_part_of_a_pair_of_loans() {
    let a = 1;
    let mut b = 2;
    let pair = (&a, &b);
    let left = &pair.0;
    b = 7;
    println!("a part of a pair of loans: {} {}", left, b);
}

fn written_from_what_was_read() {
    let mut x = 1;
    let r = &x;
    x = *r + 1;
    let m = &mut x;
    *m += 1;
    let y = x;
    let m2 = &mut x;
    *m2 += y;
    println!("written from what was read: {}", x);
}

fn said_only_if_it_fails() {
    let mut count = 0u32;
    let counter = &mut count;
    *counter += 1;
    assert!(*counter == 1, "the count was {}", count);
    *counter += 1;
    println!("said only if it fails: {}", count);
}

fn a_closure_takes_the_number_only() {
    let mut a = 1u32;
    let pair = (&mut a, 5u32);
    *pair.0 += 1;
    let add = move || pair.1 + 1;
    a += 3;
    println!("a closure takes the number only: {} {}", add(), a);
    let mut b = 1u32;
    let other = (&mut b, 6u32);
    *other.0 += 1;
    let read = || other.1 + 1;
    b += 3;
    println!("a closure takes the number only: {} {}", read(), b);
}

fn a_closure_done_with() {
    let mut count = 0;
    let mut bump = || count += 1;
    bump();
    bump();
    println!("a closure done with: {}", count);
    count += 1;
    let base = 10;
    let add = |n: u32| n + base;
    println!("a closure done with: {} {} {}", add(1), base, count);
}

fn the_longest_kept() {
    let mut names = vec![String::from("ash"), String::from("rowan"), String::from("oak")];
    let mut longest = &names[0];
    for name in &names {
        if name.len() > longest.len() {
            longest = name;
        }
    }
    println!("the longest kept: {}", longest);
    names.push(String::from("elm"));
    for i in 0..names.len() {
        names[i].push('!');
    }
    for name in names.iter_mut() {
        name.push('?');
    }
    for name in names.clone() {
        names.push(name);
    }
    println!("the longest kept: {}", names.len());
}

fn a_lamp_lit() {
    let mut lamp = Lamp::Off;
    brighten(&mut lamp);
    brighten(&mut lamp);
    let level = level_of(&lamp);
    lamp = Lamp::Off;
    println!("a lamp lit: {} {}", level, level_of(&lamp));
}

fn a_slot_filled_and_emptied() {
    let mut slot = Some(4u32);
    if let Some(n) = slot.as_mut() {
        *n += 1;
    }
    let had = slot.take();
    slot = Some(1);
    let mut a = 1;
    let mut b = 2;
    std::mem::swap(&mut a, &mut b);
    let was = std::mem::replace(&mut a, 9);
    println!("a slot filled and emptied: {:?} {:?} {} {} {}", had, slot, a, b, was);
}

fn counted_in_a_map() {
    let mut seen: HashMap<String, u32> = HashMap::new();
    for word in ["ash", "oak", "ash"] {
        *seen.entry(word.to_string()).or_insert(0) += 1;
    }
    let key = String::from("elm");
    if !seen.contains_key(&key) {
        seen.insert(key.clone(), 5);
    }
    match seen.get("rowan") {
        Some(n) => println!("counted in a map: {}", n),
        None => {
            seen.insert(String::from("rowan"), 1);
        }
    }
    println!("counted in a map: {} {} {}", seen["ash"], seen["elm"], seen["rowan"]);
}

fn text_made_from_itself() {
    let mut text = String::from(" hum ");
    text.push_str(&text.clone());
    text = text.trim().to_string();
    let n = text.len();
    text.push_str(&n.to_string());
    let view = View { text: &text };
    println!("text made from itself: {}", view.text);
    text.push('!');
    println!("text made from itself: {}", text);
}

fn summed_and_added() {
    let mut pots = vec![1u32, 2, 3];
    let total: u32 = pots.iter().sum();
    pots.push(total);
    let doubled: Vec<u32> = pots.iter().map(|n| n * 2).collect();
    pots.extend(doubled);
    println!("summed and added: {:?}", pots);
}

fn shared_and_changed() {
    let shared = Rc::new(RefCell::new(vec![1u32]));
    let other = Rc::clone(&shared);
    shared.borrow_mut().push(2);
    other.borrow_mut().push(3);
    let n = shared.borrow().len();
    println!("shared and changed: {} {:?}", n, other.borrow());
}

fn found_in_a_loop() {
    let mut rows = vec![vec![1u32, 2], vec![3]];
    let mut found = None;
    'search: for row in &rows {
        for cell in row {
            if *cell == 3 {
                found = Some(*cell);
                break 'search;
            }
        }
    }
    rows.push(vec![found.unwrap_or(0)]);
    let mut n = 0;
    let last = loop {
        let row = &mut rows[n];
        row.push(0);
        n += 1;
        if n == rows.len() {
            break rows[n - 1].len();
        }
    };
    println!("found in a loop: {:?} {}", rows, last);
}

fn only_a_number_comes_back() {
    let mut title = String::from("  tides ");
    let n = title.trim().len();
    title.clear();
    let mut shelf = vec![3u32, 9];
    let count = shelf.iter().count();
    shelf.push(count as u32);
    let greatest = shelf.iter().copied().max();
    shelf.push(4);
    let total = shelf.iter().fold(0, |sum, book| sum + book);
    shelf.push(total);
    let top = shelf.last().copied();
    shelf.push(1);
    let first_twice = shelf.first().map(|book| book * 2);
    shelf.clear();
    println!("only a number comes back: {} {:?} {:?} {:?} {:?}", n, greatest, top, first_twice, shelf);
}

fn a_copy_comes_back() {
    let mut shelf = vec![3u32];
    let copy = shelf.clone();
    shelf.push(4);
    let lent = &shelf;
    let again = lent.clone();
    shelf.push(5);
    let x = 7u32;
    let mut loans: Vec<&u32> = vec![&x];
    let same = loans.clone();
    loans.push(&x);
    let names: Vec<&str> = vec!["ebb"];
    let mut names = names;
    let first = names.first().cloned();
    names.push("flow");
    let mut later = shelf.clone().into_iter();
    shelf.push(6);
    println!(
        "a copy comes back: {:?} {:?} {:?} {:?} {:?} {:?} {:?}",
        copy,
        again,
        same,
        first,
        names,
        later.next(),
        shelf
    );
}

fn what_comes_back_is_of_something_else() {
    let mut shelf = vec![3u32];
    let other = vec![String::from("ebb")];
    let maybe = Some(&other);
    let length = maybe.map(|books| books.len());
    let empty: Option<&Vec<u32>> = None;
    let first = empty.and(other.first());
    shelf.push(4);
    let title = "tides".to_string();
    let held = title.clone();
    let seen = held.as_str();
    let mut title = title;
    title.push('!');
    println!(
        "what comes back is of something else: {:?} {:?} {:?} {} {}",
        length, first, shelf, seen, title
    );
}

fn made_anew_from_what_is_gone_over() {
    let mut names = vec![String::from("ebb"), String::from("flow")];
    let lengths: usize = names.iter().map(|name| names.len() + name.len()).sum();
    names.push(String::from("neap"));
    let loud: Vec<String> = names.iter().rev().map(|name| name.to_uppercase()).collect();
    names.clear();
    let mut shelf = vec![3u32, 4];
    let taken: Vec<u32> = shelf.drain(..).collect();
    shelf.push(1);
    if let Some(book) = taken.iter().find(|book| **book > 3).copied() {
        shelf.push(book);
    }
    let mut stack = vec![1u32];
    while let Some(top) = stack.last() {
        if *top > 3 {
            break;
        }
        let n = *top;
        stack.push(n + 1);
    }
    println!(
        "made anew from what is gone over: {} {:?} {:?} {:?} {:?}",
        lengths, loud, taken, shelf, stack
    );
}

fn looked_up_and_put_back() {
    let mut pages: HashMap<String, u32> = HashMap::new();
    let key = String::from("tides");
    let n = match pages.get(&key) {
        Some(count) => *count,
        None => 0,
    };
    pages.insert(key.clone(), n + 1);
    *pages.entry(key.clone()).or_insert(0) += 1;
    let found = pages.keys().next().cloned();
    let had = pages[&key];
    pages.clear();
    let mut cell = RefCell::new(4u32);
    let inside = *cell.borrow();
    cell = RefCell::new(inside + 1);
    *cell.borrow_mut() += 1;
    println!("looked up and put back: {:?} {} {} {}", found, had, pages.len(), cell.borrow());
}

fn copied_out_of_the_block() {
    let outside;
    {
        let inside = 1u32;
        outside = inside;
    }
    let stays = 5u32;
    let lent;
    {
        lent = &stays;
    }
    let length;
    {
        let label = String::from("wool");
        length = label.len();
    }
    let seen;
    {
        let cell = RefCell::new(3u32);
        let guard = cell.borrow();
        seen = *guard;
    }
    let bales = vec![4u32];
    let first;
    {
        let near = &bales;
        first = near.first();
    }
    let doubled = {
        let inside = 4u32;
        let near = &inside;
        *near * 2
    };
    println!(
        "copied out of the block: {} {} {} {} {:?} {}",
        outside, lent, length, seen, first, doubled
    );
}

fn kept_for_as_long_as_it_is_used() {
    let kept: &String = &String::from("kept");
    let n = String::from("gone").as_str().len();
    let part = &(String::from("left"), 2u32).0;
    let dummy = 0u32;
    let mut last = &dummy;
    let mut total = *last;
    for turn in 0..3u32 {
        let bale = turn * 2;
        last = &bale;
        total += *last;
    }
    println!("kept for as long as it is used: {} {} {} {}", kept, n, part, total);
}

// What follows `mark` in `line`: the mark itself where the line has none.
fn after_mark<'a>(line: &'a str, mark: &'a str) -> &'a str {
    let found;
    if let Some((_, rest)) = line.split_once(mark) {
        found = rest;
    } else {
        found = mark;
    }
    found
}

fn text_of<'a>(view: View<'a>) -> &'a str {
    let near = &view;
    near.text
}

fn the_rest<'a>(text: &'a str) -> &'a str {
    let trimmed = text.trim();
    let rest = &trimmed[1..];
    rest
}

fn words_of<'a>(text: &'a str) -> Vec<&'a str> {
    let words: Vec<&str> = text.split(' ').collect();
    words
}

fn first_of<'a>(labels: &'a Vec<String>) -> &'a str {
    let first = &labels[0];
    first.as_str()
}

fn fixed() -> &'static str {
    let all = "abcdef";
    &all[1..]
}

fn one_more<'a>(n: &'a mut u32) -> &'a mut u32 {
    let again = &mut *n;
    *again += 1;
    again
}

fn lengths_of(labels: Vec<String>) -> Vec<usize> {
    labels.iter().map(|label| label.len()).collect()
}

fn the_last_of(labels: Vec<String>) -> Option<String> {
    labels.iter().max().cloned()
}

fn split_up(label: String) -> Vec<String> {
    label.split(' ').map(|word| word.to_string()).collect()
}

fn found_in<'a>(bales: &'a [u32], wanted: u32) -> Option<&'a u32> {
    for bale in bales {
        if *bale == wanted {
            return Some(bale);
        }
    }
    None
}

fn the_first_name<'a>(names: Vec<&'a str>) -> &'a str {
    names[0]
}

// What a block ends with is lent for as long as something reads it: and
// nothing reads the value of a statement.
fn nothing_reads_it(ebb: bool) -> u32 {
    if ebb {
        let low = 2u32;
        &low
    } else {
        &7
    };
    match ebb {
        true => {
            let low = 3u32;
            &low
        }
        false => &7,
    };
    'berth: {
        let low = 4u32;
        if ebb {
            break 'berth &7;
        }
        &low
    };
    {
        let low = 5u32;
        &low
    };
    9
}

// A reference to a reference does where the reference is wanted, and what
// is taken there is the inner one: the outer one was lent a variable of this
// function, and the inner one was not.
fn seen_through<'a>(depth: &'a u32, kept: &mut Vec<&'a u32>) -> &'a u32 {
    let near = &depth;
    kept.push(near);
    let again: &u32 = near;
    if *again > 3 {
        return near;
    }
    loop {
        break near;
    }
}

// What is handed back is lent on every way on from where it was lent: so
// each of these lends it only on the way that hands it back, or reads it and
// no more on the others, or has the reference refer to something else first.
fn lent_in_the_branch<'a>(nets: &'a mut Vec<u32>, full: bool) -> &'a u32 {
    if full {
        let first = &nets[0];
        return first;
    }
    nets.push(1);
    &nets[0]
}

fn read_on_the_other_way<'a>(nets: &'a mut Vec<u32>, full: bool) -> &'a u32 {
    let first = &nets[0];
    if full {
        return first;
    }
    let count = nets.len();
    &nets[count - 1]
}

fn another_net<'a>(mut nets: &'a mut Vec<u32>, spare: &'a mut Vec<u32>, full: bool) -> &'a u32 {
    let first = &nets[0];
    if full {
        return first;
    }
    nets = spare;
    nets.push(1);
    &nets[0]
}

fn found_or_added(nets: &mut Vec<u32>, wanted: u32) -> &mut u32 {
    for at in 0..nets.len() {
        if nets[at] == wanted {
            return &mut nets[at];
        }
    }
    nets.push(wanted);
    nets.last_mut().unwrap()
}

fn counted_under<'a>(catch: &'a mut HashMap<String, u32>, name: &str) -> &'a mut u32 {
    if !catch.contains_key(name) {
        catch.insert(name.to_string(), 0);
    }
    catch.get_mut(name).unwrap()
}

fn one_part_lent(pair: &mut (u32, u32)) -> &mut u32 {
    let near = &mut pair.0;
    pair.1 += 1;
    near
}

fn the_first_big(nets: &mut Vec<u32>) -> Option<&mut u32> {
    let mut at = 0;
    while at < nets.len() {
        if nets[at] > 3 {
            return Some(&mut nets[at]);
        }
        nets[at] += 1;
        at += 1;
    }
    None
}

fn lent_where_it_is_handed_back() {
    let mut nets = vec![2u32, 4];
    let mut spare = vec![8u32];
    let mut catch = HashMap::new();
    let mut pair = (1u32, 2u32);
    let a = *lent_in_the_branch(&mut nets, false);
    let b = *read_on_the_other_way(&mut nets, false);
    let c = *another_net(&mut nets, &mut spare, false);
    *found_or_added(&mut nets, 9) += 1;
    *counted_under(&mut catch, "cod") += 2;
    *counted_under(&mut catch, "cod") += 3;
    *one_part_lent(&mut pair) += 5;
    let big = the_first_big(&mut nets).copied();
    println!(
        "lent where it is handed back: {} {} {} {:?} {:?} {:?} {:?} {:?}",
        a, b, c, nets, spare, catch, pair, big
    );
}

// A `&mut` that is passed on is lent anew, and not given away: so it can be
// passed on again, and used between. It is not lent until the call is come
// to, so what else the call is made with can read it.
struct Tray<'a> {
    sorts: &'a mut Vec<u32>,
}

impl<'a> Tray<'a> {
    fn shake(&mut self) {
        self.sorts.push(7);
    }
}

struct Bench {
    spares: Vec<u32>,
    jobs: u32,
}

impl Bench {
    fn set(&mut self, into: &mut Vec<u32>, depth: usize) {
        into.push(depth as u32);
        self.jobs += 1;
    }

    fn day(&mut self) {
        clocked(self);
        self.jobs += cast(&mut self.spares);
        clocked(self);
        self.spares.push(1);
    }
}

fn clocked(bench: &mut Bench) {
    bench.jobs += 1;
}

fn cast(sorts: &mut Vec<u32>) -> u32 {
    sorts.push(1);
    sorts.len() as u32
}

fn cast_to(sorts: &mut Vec<u32>, depth: usize) {
    sorts.push(depth as u32);
}

fn weighed(sorts: &Vec<u32>) -> usize {
    sorts.len()
}

fn tied(galley: &mut Vec<u32>, proof: &mut Vec<u32>) {
    galley.push(proof.len() as u32);
}

fn the_first(sorts: &mut Vec<u32>) -> &mut u32 {
    &mut sorts[0]
}

fn passed_on_and_on(sorts: &mut Vec<u32>, bench: &mut Bench) {
    cast_to(sorts, sorts.len());
    bench.set(sorts, sorts.len());
    let pour = |mould: &mut Vec<u32>, depth: usize| mould.push(depth as u32);
    pour(sorts, sorts.len());
    cast(sorts);
    let weight = weighed(sorts);
    cast_to(sorts, weight);
    for _ in 0..2 {
        cast(sorts);
    }
    while weighed(sorts) < 10 {
        cast(sorts);
    }
}

fn lent_on_for_a_while(sorts: &mut Vec<u32>) {
    let again: &mut Vec<u32> = sorts;
    again.push(1);
    sorts.push(2);
    let mut tray = Tray { sorts: sorts };
    tray.shake();
    tray.shake();
    sorts.push(3);
    let seen: &Vec<u32> = sorts;
    let weight = seen.len();
    sorts.push(weight as u32);
    let slot = the_first(sorts);
    *slot += 1;
    sorts.push(4);
}

fn read_while_it_is_read(sorts: &mut Vec<u32>) -> usize {
    let first = &sorts[0];
    let weight = weighed(sorts);
    weight + *first as usize
}

fn given_away_for_good(sorts: &mut Vec<u32>) -> usize {
    let mine = sorts;
    cast(mine);
    weighed(mine)
}

fn one_or_the_other<'a>(
    sorts: &'a mut Vec<u32>,
    spare: &'a mut Vec<u32>,
    worn: bool,
) -> &'a mut Vec<u32> {
    let pick: &mut Vec<u32> = if worn { spare } else { sorts };
    pick.push(1);
    pick
}

fn handed_straight_back(sorts: &mut Vec<u32>, early: bool) -> &mut Vec<u32> {
    if early {
        return sorts;
    }
    sorts.push(1);
    sorts
}

fn each_in_its_turn(trays: &mut Vec<Vec<u32>>) {
    for tray in trays.iter_mut() {
        cast(tray);
        tray.push(2);
        cast(tray);
    }
    if let Some(tray) = trays.get_mut(0) {
        cast(tray);
    }
}

fn passed_on() {
    let mut sorts = vec![5u32];
    let mut spare = vec![6u32];
    let mut bench = Bench { spares: vec![], jobs: 0 };
    passed_on_and_on(&mut sorts, &mut bench);
    bench.day();
    lent_on_for_a_while(&mut spare);
    let read = read_while_it_is_read(&mut spare);
    let kept = given_away_for_good(&mut spare);
    tied(&mut sorts, &mut spare);
    one_or_the_other(&mut sorts, &mut spare, true).push(8);
    handed_straight_back(&mut sorts, false).push(9);
    let mut trays = vec![vec![1u32], vec![]];
    each_in_its_turn(&mut trays);
    std::mem::swap(&mut sorts, &mut spare);
    println!(
        "passed on: {:?} {:?} {} {:?} {} {} {:?}",
        sorts, spare, bench.jobs, bench.spares, read, kept, trays
    );
}

// A reference that is copied out of a list is no loan of the list: the list
// can go, so long as what was lent stays.
fn the_list_can_go() {
    let hymn = String::from("morning has come");
    let opening;
    let found;
    {
        let lines = vec![hymn.as_str()];
        let mut by_number = HashMap::new();
        by_number.insert(1u32, hymn.as_str());
        opening = lines[0];
        found = by_number[&1];
    }
    println!("the list can go: {} {}", opening.len(), found.len());
}

// What a function of the program's own hands back holds what its signature
// says, and no more: not what was lent under another name, and nothing where
// what comes back is no reference.
struct Reader<'a> {
    page: &'a str,
    at: usize,
}

impl<'a> Reader<'a> {
    fn open(page: &'a str) -> Self {
        Reader { page, at: 0 }
    }

    fn unread(&self) -> &'a str {
        &self.page[self.at..]
    }

    fn read_so_far(&self) -> &str {
        &self.page[..self.at]
    }

    fn on(&mut self) -> &mut Self {
        self.at += 1;
        self
    }

    fn turn_to(&mut self, page: &'a str) {
        self.page = page;
        self.at = 0;
    }

    fn shut(self) -> &'a str {
        self.page
    }
}

struct Shelf<T> {
    books: Vec<T>,
}

impl<T> Shelf<T> {
    fn shelve(&mut self, book: T) -> &mut Self {
        self.books.push(book);
        self
    }

    fn last(&self) -> Option<&T> {
        self.books.last()
    }

    fn has_room(&self, _for_this: &T) -> bool {
        self.books.len() < 3
    }
}

fn without_prefix<'a, 'b>(text: &'a str, prefix: &'b str) -> &'a str {
    text.strip_prefix(prefix).unwrap_or(text)
}

fn its_length(text: &str) -> usize {
    text.len()
}

fn a_copy(text: &str) -> String {
    text.to_string()
}

fn a_motto(_of: &str) -> &'static str {
    "nil desperandum"
}

fn opening(text: &str) -> &str {
    text.split(' ').next().unwrap_or("")
}

fn noted<'a>(margin: &mut Vec<&'a str>, note: &'a str) {
    margin.push(note);
}

fn by_what_is_said() {
    let mut title = "on the shelf".to_string();
    let length = its_length(&title);
    let copy = a_copy(&title);
    let motto = a_motto(&title);
    let first = opening(&title).to_string();
    title.clear();
    let page = String::from("it was a dark night");
    let kept;
    let unread;
    let shut;
    {
        let blurb = String::from("it was ");
        kept = without_prefix(&page, &blurb);
        let later = after_mark(&page, &blurb).len();
        let mut reader = Reader::open(&page);
        reader.on().on();
        unread = reader.unread();
        let so_far = reader.read_so_far().len();
        reader.turn_to(&page);
        shut = reader.shut();
        println!("by what is said: {} {}", later, so_far);
    }
    let mut shelf = Shelf { books: Vec::new() };
    shelf.shelve(page.as_str()).shelve("an atlas");
    let last = shelf.last().copied();
    let room = shelf.has_room(&"a primer");
    shelf.shelve("a primer");
    let mut margin: Vec<&str> = Vec::new();
    noted(&mut margin, &page);
    noted(&mut margin, "see p. 4");
    println!(
        "by what is said: {} {} {} {} {} {} {} {:?} {} {} {:?}",
        length,
        copy,
        motto,
        first,
        kept,
        unread,
        shut,
        last,
        room,
        shelf.books.len(),
        margin
    );
}

// A closure may hand back what was lent of a variable of the code around it:
// that is none of its own, and does not go when it has run.
fn lent_by_the_code_around() {
    let hymn = "abide with me".to_string();
    let other = " ".to_string();
    let later = || after_mark(&hymn, &other);
    let first = || opening(&hymn);
    println!("lent by the code around: {} {}", later(), first());
}

fn handed_back() {
    let wool = "wool".to_string();
    let flax = "fl ax".to_string();
    let labels = vec![wool.clone(), flax.clone()];
    let mut n = 1u32;
    *one_more(&mut n) += 1;
    println!(
        "handed back: {} {} {} {:?} {} {} {}",
        after_mark(&wool, &flax),
        text_of(View { text: &wool }),
        the_rest(" flax "),
        words_of(&flax),
        first_of(&labels),
        fixed(),
        n
    );
    println!(
        "handed back: {:?} {:?} {:?} {:?} {}",
        lengths_of(labels.clone()),
        the_last_of(labels.clone()),
        split_up(flax.clone()),
        found_in(&[4, 5], 5),
        the_first_name(vec!["ebb", "flow"])
    );
    let shoal = 2u32;
    let deep = 9u32;
    let mut soundings = Vec::new();
    let first = seen_through(&shoal, &mut soundings);
    let second = seen_through(&deep, &mut soundings);
    println!(
        "handed back: {} {} {:?} {}",
        first,
        second,
        soundings,
        nothing_reads_it(true) + nothing_reads_it(false)
    );
}

// ------------------------------------------------------------------
// What a closure borrows, it borrows where it is written, and for as long as
// it may still be called: no longer. And it borrows no more than its body
// names: one field of a struct, and not the others.

struct Kiln {
    pots: Vec<u32>,
    heat: u32,
    potter: String,
    fired: HashMap<String, u32>,
}

impl Kiln {
    fn stoked(&mut self) {
        self.pots.iter_mut().for_each(|pot| *pot += self.heat);
    }

    fn weight(&self) -> u32 {
        let mut sum = 0;
        self.pots.iter().for_each(|pot| sum += *pot);
        sum
    }

    fn fired_as(&mut self, glaze: &str) -> u32 {
        let heat = self.heat;
        *self.fired.entry(glaze.to_string()).or_insert_with(|| heat * 2)
    }

    fn loaded(&mut self) -> usize {
        let mut load = |pot: u32| self.pots.push(pot);
        let signed = self.potter.len();
        load(signed as u32);
        load(1);
        self.pots.len()
    }

    fn hotter_than_it(&self) -> impl Iterator<Item = &u32> + '_ {
        self.pots.iter().filter(|pot| **pot > self.heat)
    }

    fn the_hot_ones(&self) -> Vec<&u32> {
        self.pots.iter().filter(|pot| **pot > self.heat).collect()
    }

    fn warmer_by(&self) -> Box<dyn Fn(u32) -> u32 + '_> {
        Box::new(move |pot| pot + self.heat)
    }
}

fn called_by<F: FnMut(u32)>(mut each: F) {
    each(3);
    each(4);
}

fn weighed_by<F: Fn() -> usize>(scale: F) -> usize {
    scale() + 1
}

fn shelved<'a, F: Fn() -> usize + 'a>(count: F) -> Box<dyn Fn() -> usize + 'a> {
    Box::new(count)
}

fn passed_through<T>(thing: T) -> T {
    thing
}

fn a_glaze_by(depth: u32) -> impl Fn(u32) -> u32 {
    move |coat| coat + depth
}

fn turns_of_the_wheel() -> impl FnMut() -> u32 {
    let mut turns = 0;
    move || {
        turns += 1;
        turns
    }
}

// the inner closure is given to the outer one, which is not said to `move`
fn handed_on_inside(potter: String) -> impl FnOnce() -> usize {
    let inner = move || potter.len();
    let outer = || {
        let mine = inner;
        mine() + 2
    };
    outer
}

fn given_up_when_done(kiln: &mut Kiln) -> u32 {
    let mut stoke = || kiln.heat += 10;
    stoke();
    stoke();
    let kiln = passed_through(kiln);
    kiln.heat
}

fn lent_to_closures() {
    // written to by one, and free again when that one is done with
    let mut pots = vec![1];
    let mut throw = |pot| pots.push(pot);
    throw(2);
    throw(3);
    pots.push(4);
    println!("{:?}", pots);

    // read by two, and by the code around them
    let count = || pots.len();
    let sum = || pots.iter().sum::<u32>();
    println!("{} {} {}", count(), sum(), pots.len());

    // one that writes, and then another
    let mut cracked = 0;
    let mut crack = || cracked += 1;
    crack();
    let mut mend = || cracked -= 1;
    mend();
    println!("{}", cracked);

    // one side of a pair written to, the other lent
    let mut pair = (vec![1], String::from("slip"));
    let mut add = |pot| pair.0.push(pot);
    let label = &pair.1;
    add(2);
    println!("{} {:?}", label, pair.0);

    // read through a reference, which is all the closure has
    let seen = &pots;
    let length = || seen.len();
    println!("{} {}", length(), pots.len());

    // a number copied into it
    let depth = 5;
    let deeper = move |by: u32| by + depth;
    println!("{} {}", deeper(1), depth);

    // what it is called with reads something else
    let mut total = 0;
    let mut tally = |n: usize| total += n;
    tally(pots.len());
    tally(pair.0.len());
    println!("{}", total);

    // a new one each time round
    for turn in 0..2 {
        let mut throw = |pot| pots.push(pot);
        throw(turn);
    }
    println!("{:?}", pots);

    // lent to what calls it, and back when that is done
    let mut got = Vec::new();
    called_by(|pot| got.push(pot));
    called_by(|pot| got.push(pot + 10));
    println!("{:?}", got);

    // one inside another
    let outer = || {
        let inner = || pots.len();
        inner() + 1
    };
    println!("{} {}", outer(), pots.len());
    {
        let mut outer = || {
            let mut inner = || pots.push(9);
            inner();
        };
        outer();
    }
    pots.push(8);
    println!("{:?}", pots);

    // kept in a row, for as long as the row is
    let potter = String::from("Maud");
    let signs: Vec<Box<dyn Fn(&str) -> String + '_>> = vec![
        Box::new(|pot| format!("{} by {}", pot, potter)),
        Box::new(|pot| pot.to_uppercase()),
    ];
    for sign in &signs {
        println!("{}", sign("jug"));
    }
    println!("{}", potter);

    // what one hands back is of what it borrowed, not of the closure
    let glazes = vec![String::from("ash"), String::from("salt")];
    let first = || &glazes[0];
    let ash = first();
    println!("{} {}", ash, glazes.len());

    // what was handed a closure, and gave back a number, keeps nothing
    let mut mark = String::from("x");
    let weight = weighed_by(|| mark.len());
    mark.push('y');
    println!("{} {}", weight, mark);

    // and what gave back the closure keeps what it borrowed, for that long
    {
        let count = shelved(|| mark.len());
        println!("{}", count());
    }
    mark.push('z');
    println!("{}", mark);

    // asked only if there is nothing there
    let mut asked = false;
    let named: Option<&str> = None;
    let name = named.unwrap_or_else(|| {
        asked = true;
        "nobody"
    });
    println!("{} {}", asked, name);

    // sorted by what is looked up in something else
    let mut shelf = vec!["jug", "bowl", "cup"];
    let mut ranks = HashMap::new();
    ranks.insert("jug", 2);
    ranks.insert("bowl", 3);
    ranks.insert("cup", 1);
    shelf.sort_by_key(|pot| ranks[pot]);
    println!("{:?} {}", shelf, ranks.len());

    // made in one arm of a match
    let mut log = Vec::new();
    match shelf.first() {
        Some(pot) => {
            let mut note = |n: usize| log.push(n);
            note(pot.len());
        }
        None => log.push(0),
    }
    println!("{:?}", log);

    // emptied and filled by turns
    let mut stack = vec![2u32];
    let mut popped = 0;
    while let Some(top) = stack.pop() {
        let mut put = |n: u32| stack.push(n);
        if top > 0 {
            put(top - 1);
        }
        popped += 1;
    }
    println!("{} {}", popped, stack.len());

    let mut kiln = Kiln { pots: vec![5, 30], heat: 20, potter: String::from("Maud"), fired: HashMap::new() };
    kiln.stoked();
    println!("{} {}", kiln.weight(), kiln.fired_as("ash"));
    println!("{}", kiln.loaded());
    println!("{} {:?}", kiln.hotter_than_it().count(), kiln.the_hot_ones());
    println!("{}", kiln.warmer_by()(1));
    println!("{}", given_up_when_done(&mut kiln));
    println!("{} {}", a_glaze_by(2)(3), handed_on_inside(String::from("Maud"))());
    let mut wheel = turns_of_the_wheel();
    println!("{} {}", wheel(), wheel());
}

// ------------------------------------------------------------------
// A pattern that names a part by reference borrows the part, and no more of
// what it is matched against: for as long as the name is used.

struct Wagon {
    load: u32,
    next: Option<Box<Wagon>>,
}

enum Points {
    Straight(u32),
    Turned { to: u32 },
}

struct SignalBox {
    points: Points,
    bell: Option<Vec<u32>>,
    waiting: Vec<u32>,
    passed: Vec<u32>,
    levers: HashMap<String, u32>,
}

fn train_load(mut wagon: &Wagon) -> u32 {
    let mut load = wagon.load;
    while let Some(next) = &wagon.next {
        load += next.load;
        wagon = next;
    }
    load
}

fn coupled_on(mut wagon: &mut Wagon, load: u32) {
    while let Some(ref mut next) = wagon.next {
        wagon = next;
    }
    wagon.next = Some(Box::new(Wagon { load, next: None }));
}

impl SignalBox {
    fn pulled(&mut self, lever: &str) {
        if let Some(pulls) = self.levers.get_mut(lever) {
            *pulls += 1;
        } else {
            self.levers.insert(lever.to_string(), 1);
        }
    }

    fn thrown(&mut self) {
        match &mut self.points {
            Points::Straight(trains) => {
                *trains += 1;
                if *trains > 1 {
                    self.points = Points::Turned { to: 2 };
                }
            }
            Points::Turned { to } => *to += 1,
        }
    }

    fn set_back(&mut self) {
        match self.points {
            Points::Straight(ref mut trains) => *trains = 0,
            Points::Turned { .. } => self.points = Points::Straight(0),
        }
        self.waiting.push(1);
    }

    fn silenced(&mut self) {
        if let Some(ref mut rings) = self.bell {
            rings.clear();
        }
        self.bell = None;
    }

    fn all_through(&mut self) {
        loop {
            match self.waiting.pop() {
                Some(train) => self.passed.push(train),
                None => break,
            }
        }
    }
}

fn taken_apart(signal_box: &mut SignalBox) -> usize {
    let SignalBox { waiting, passed, .. } = &mut *signal_box;
    waiting.push(7);
    if let Some(first) = passed.first_mut() {
        *first += 1;
    }
    signal_box.waiting.len()
}

fn the_heavier<'a>(wagons: &'a [Wagon]) -> Option<&'a Wagon> {
    let mut best: Option<&Wagon> = None;
    for wagon in wagons {
        match best {
            Some(found) if found.load >= wagon.load => {}
            _ => best = Some(wagon),
        }
    }
    best
}

fn emptied(slot: &mut Option<String>) -> String {
    match slot {
        Some(text) => std::mem::take(text),
        None => String::new(),
    }
}

fn its_parts_swapped(pair: &mut (u32, u32)) {
    let (up, down) = pair;
    std::mem::swap(up, down);
    pair.0 += 1;
}

fn lent_by_patterns() {
    // named, and done with before it is given a new value
    let mut slot = Some(String::from("up"));
    if let Some(ref name) = slot {
        println!("{}", name);
    }
    slot = None;
    println!("{:?}", slot);

    // two parts named, each lent apart from the other
    let mut pair = (1, 2);
    let (ref mut up, ref mut down) = pair;
    *up += 1;
    *down += 1;
    pair.0 += 10;
    its_parts_swapped(&mut pair);
    println!("{:?}", pair);

    // one part named, and another written to
    let mut wagon = Wagon { load: 3, next: None };
    let Wagon { ref mut load, .. } = wagon;
    wagon.next = None;
    *load += 1;
    println!("{}", wagon.load);

    // the last use of the name is before the slot is emptied
    let mut top = Some(String::new());
    while let Some(ref mut text) = top {
        text.push('x');
        if text.len() > 2 {
            top = None;
        }
    }
    println!("{:?}", top);

    // a guard reads it, and another arm writes
    let mut flag = Some(String::from("red"));
    match flag {
        Some(ref colour) if colour.len() > 5 => println!("{}", colour),
        Some(_) => flag = None,
        None => {}
    }
    println!("{:?}", flag);

    // either way round
    let mut reading: Result<u32, u32> = Ok(1);
    match reading {
        Ok(ref n) | Err(ref n) => println!("{}", n),
    }
    reading = Err(2);
    println!("{:?}", reading);

    // only a number comes out of the match
    let mut named = Some(String::from("down"));
    let length = match named {
        Some(ref name) => name.len(),
        None => 0,
    };
    named = None;
    println!("{} {:?}", length, named);

    // a row taken apart, and done with
    let mut row = [1, 2, 3];
    if let [ref mut first, ..] = row {
        *first += 1;
    }
    row[1] = 0;
    println!("{:?}", row);

    // counted down where it lies
    let mut stack = vec![2u32, 1];
    while let Some(top) = stack.last_mut() {
        if *top == 0 {
            stack.pop();
        } else {
            *top -= 1;
        }
    }
    println!("{}", stack.len());

    let mut train = Wagon { load: 1, next: None };
    coupled_on(&mut train, 2);
    coupled_on(&mut train, 3);
    println!("{}", train_load(&train));
    let wagons = vec![Wagon { load: 4, next: None }, Wagon { load: 9, next: None }];
    println!("{:?}", the_heavier(&wagons).map(|w| w.load));

    let mut signal_box = SignalBox {
        points: Points::Straight(0),
        bell: Some(vec![1]),
        waiting: vec![3, 4],
        passed: vec![],
        levers: HashMap::new(),
    };
    signal_box.pulled("home");
    signal_box.pulled("home");
    signal_box.thrown();
    signal_box.thrown();
    signal_box.thrown();
    signal_box.set_back();
    signal_box.silenced();
    signal_box.all_through();
    println!("{}", taken_apart(&mut signal_box));
    println!("{:?} {:?}", signal_box.passed, signal_box.levers.get("home"));
    if let Points::Straight(trains) = signal_box.points {
        println!("{}", trains);
    }
    let mut text = Some(String::from("clear"));
    println!("{}", emptied(&mut text));
    println!("{:?}", text);
}

// ------------------------------------------------------------------
// More that a careless checker would turn away. Each of these was refused by
// a checker that had been broken on purpose, to see whether any test would
// notice.

enum Gauge {
    Dial(u32),
    Bar(u32),
}

struct Chart<'a> {
    soundings: &'a Vec<u32>,
}

// The code does not go on after what never comes back.
fn stopped_short(soundings: &mut Vec<u32>, stop: bool) -> u32 {
    let first = &soundings[0];
    if stop {
        soundings.clear();
        panic!("stopped");
    }
    *first
}

fn left_for_good(soundings: &mut Vec<u32>, stop: bool) -> u32 {
    let first = &soundings[0];
    if stop {
        soundings.clear();
        std::process::exit(1);
    }
    *first
}

// Two elements of an array are apart, where a pattern names them.
fn ends_swapped() -> [u32; 3] {
    let mut row = [1, 2, 3];
    let [ref mut first, _, ref mut last] = row;
    std::mem::swap(first, last);
    row
}

// What a closure that sifts an iterator has borrowed is not poured into a
// list along with what the iterator gives.
fn sifted_into_a_list() {
    let mut barred = vec!["b"];
    let words = vec!["a", "b", "c"];
    let mut kept: Vec<&str> = Vec::new();
    kept.extend(words.iter().copied().filter(|w| !barred.contains(w)));
    barred.push("c");
    println!("sifted: {:?} {:?}", kept, barred);
}

// A function that says which of two lifetimes it hands back is taken at its
// word.
fn the_key<'k, 'v>(entry: &(&'k str, &'v str)) -> &'k str {
    entry.0
}

fn key_kept() -> usize {
    let k = String::from("key");
    let key;
    {
        let v = String::from("value");
        let entry = (k.as_str(), v.as_str());
        key = the_key(&entry);
    }
    key.len()
}

// A pattern that only reads a part lends it to be read, and no more.
fn read_beside(pair: (String, u32)) -> usize {
    let (ref name, _) = pair;
    let again = &pair.0;
    name.len() + again.len() + pair.1 as usize
}

// One of two things that were put together, taken out again: it holds none
// of what the other did.
fn one_side_changed() {
    let mut left = String::from("l");
    let right = String::from("r");
    let pair = (left.as_str(), right.as_str());
    let (_, r) = pair;
    left.push('!');
    println!("one side: {} {}", r, left);
}

fn one_side_of_each() {
    let mut left = String::from("l");
    let right = String::from("r");
    let pairs = vec![(left.as_str(), right.as_str())];
    let mut kept = "";
    for (_, r) in pairs {
        kept = r;
    }
    left.push('!');
    println!("one side of each: {} {}", kept, left);
}

// What one variant of an enum has is apart from what another has.
fn other_variant(mut gauge: Gauge) -> u32 {
    let seen = match gauge {
        Gauge::Dial(ref n) => Some(n),
        _ => None,
    };
    if let Gauge::Bar(ref mut n) = gauge {
        *n += 1;
    }
    seen.copied().unwrap_or(0)
}

// A list that is lent to be written to under one lifetime, and holds things
// of another, is not lent for as long as those are.
fn tallied<'a, 'b>(slate: &'b mut Vec<&'a str>) -> usize {
    slate.len()
}

fn tallied_and_chalked() {
    let mut slate = vec!["ebb"];
    let n = tallied(&mut slate);
    slate.push("flood");
    println!("tallied: {} {:?}", n, slate);
}

// A `&mut` that is itself lent to be read can still be read through, where
// a `&` is asked for by name: it is not given away there.
fn sounded(depths: &Vec<u32>) -> usize {
    depths.len()
}

fn read_in_a_row(depths: &mut Vec<u32>) -> usize {
    let again = &depths;
    let row: [&Vec<u32>; 1] = [depths];
    again.len() + row[0].len()
}

fn read_on_one_way(depths: &mut Vec<u32>, other: &Vec<u32>, first: bool) -> usize {
    let again = &depths;
    let chosen: &Vec<u32> = if first { depths } else { other };
    again.len() + chosen.len()
}

fn read_in_an_arm(depths: &mut Vec<u32>, other: &Vec<u32>, n: u8) -> usize {
    let again = &depths;
    let chosen: &Vec<u32> = match n {
        0 => depths,
        _ => other,
    };
    again.len() + chosen.len()
}

fn read_in_a_block(depths: &mut Vec<u32>) -> usize {
    let again = &depths;
    let seen: &Vec<u32> = { depths };
    again.len() + seen.len()
}

fn read_into_a_chart(depths: &mut Vec<u32>) -> usize {
    let again = &depths;
    let chart = Chart { soundings: depths };
    again.len() + chart.soundings.len()
}

fn read_by_a_function(depths: &mut Vec<u32>) -> usize {
    let again = &depths;
    let n = sounded(depths);
    again.len() + n
}

fn read_by_a_closure(depths: &mut Vec<u32>) -> usize {
    let again = &depths;
    let count = |v: &Vec<u32>| v.len();
    let n = count(depths);
    again.len() + n
}

fn read_into_an_option(depths: &mut Vec<u32>) -> usize {
    let again = &depths;
    let perhaps: Option<&Vec<u32>> = Some(depths);
    again.len() + perhaps.map(|v| v.len()).unwrap_or(0)
}

fn read_into_a_variable(depths: &mut Vec<u32>, other: &Vec<u32>) -> usize {
    let again = &depths;
    let mut seen: &Vec<u32> = other;
    let n = seen.len();
    seen = depths;
    again.len() + seen.len() + n
}

fn more_that_is_allowed() {
    let mut soundings = vec![4, 5];
    let spare = vec![3];
    println!(
        "allowed: {} {} {:?} {} {} {} {}",
        stopped_short(&mut soundings, false),
        left_for_good(&mut soundings, false),
        ends_swapped(),
        key_kept(),
        read_beside((String::from("ab"), 3)),
        other_variant(Gauge::Dial(7)),
        other_variant(Gauge::Bar(7))
    );
    sifted_into_a_list();
    one_side_changed();
    one_side_of_each();
    tallied_and_chalked();
    println!(
        "read where a reference is asked for: {} {} {} {} {} {} {} {} {}",
        read_in_a_row(&mut soundings),
        read_on_one_way(&mut soundings, &spare, true),
        read_in_an_arm(&mut soundings, &spare, 1),
        read_in_a_block(&mut soundings),
        read_into_a_chart(&mut soundings),
        read_by_a_function(&mut soundings),
        read_by_a_closure(&mut soundings),
        read_into_an_option(&mut soundings),
        read_into_a_variable(&mut soundings, &spare)
    );
}

fn main() {
    let mut v = vec![];
    copied_out_of_the_block();
    kept_for_as_long_as_it_is_used();
    handed_back();
    lent_where_it_is_handed_back();
    passed_on();
    the_list_can_go();
    by_what_is_said();
    lent_by_the_code_around();
    lent_to_closures();
    lent_by_patterns();
    only_a_number_comes_back();
    a_copy_comes_back();
    what_comes_back_is_of_something_else();
    made_anew_from_what_is_gone_over();
    looked_up_and_put_back();
    handed_on(&mut v);
    one_after_the_other();
    its_own_length();
    the_first_pushed_again();
    popped_and_pushed();
    parts_apart();
    lent_on();
    let mut at = vec![1u32];
    let mut other = vec![2u32];
    a_cursor_moved_on(&mut at, &mut other);
    through_a_reference_that_reads();
    a_part_of_a_pair_of_loans();
    written_from_what_was_read();
    said_only_if_it_fails();
    a_closure_takes_the_number_only();
    a_closure_done_with();
    the_longest_kept();
    a_lamp_lit();
    a_slot_filled_and_emptied();
    counted_in_a_map();
    text_made_from_itself();
    summed_and_added();
    shared_and_changed();
    found_in_a_loop();
    more_that_is_allowed();
}
