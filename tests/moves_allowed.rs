// The other side of tests/refuse/moved_*.rs: everything here is fine by
// rustc, though a value is moved somewhere near each use of it. A move
// checker that guessed would refuse some of it.

use std::cmp::Ordering;
use std::collections::HashMap;
use std::rc::Rc;

#[derive(Debug, Clone)]
struct Berth {
    ship: String,
    quay: u32,
    crew: Vec<String>,
}

#[derive(Debug, Clone, Copy, PartialEq)]
struct Tide {
    hour: u32,
    metres: f64,
}

#[derive(Debug)]
enum Signal {
    Flag(String),
    Lamp { colour: String, flashes: u32 },
    Quiet,
}

struct Link {
    name: String,
    next: Option<Box<Link>>,
}

enum Sole {
    Buoy(String, u32),
}

fn sink(s: String) -> usize {
    s.len()
}

fn tally(v: Vec<u32>) -> u32 {
    v.iter().sum()
}

fn peek(s: &String) -> usize {
    s.len()
}

fn given_again() {
    let mut name = String::from("Kestrel");
    println!("{}", sink(name));
    name = String::from("Petrel");
    println!("{}", name);
    let moved = name;
    name = moved.to_uppercase();
    println!("{} {}", moved, name);
}

fn given_again_on_both_sides(flip: bool) {
    let mut cargo = vec![1, 2, 3];
    if flip {
        println!("{}", tally(cargo));
        cargo = vec![4];
    } else {
        let kept = cargo;
        cargo = kept.iter().map(|n| n * 10).collect();
    }
    println!("{:?}", cargo);
}

fn gone_only_where_it_ends(stop: bool) -> usize {
    let note = String::from("cast off");
    if stop {
        return sink(note);
    }
    let again = String::from("make fast");
    if note.len() > 100 {
        sink(again);
        panic!("never");
    }
    note.len() + again.len()
}

fn once_round_the_loop() {
    let chart = String::from("soundings");
    loop {
        sink(chart);
        break;
    }
    let mut log = String::from("day one");
    for day in 2..5 {
        println!("{}", sink(log));
        log = format!("day {}", day);
    }
    println!("{}", log);
    let flags = vec![String::from("blue"), String::from("white")];
    for flag in flags {
        let hoisted = flag;
        println!("{}", sink(hoisted));
    }
    let spare = String::from("spare");
    let mut n = 0;
    while n < 3 {
        n += 1;
        if n == 2 {
            println!("{}", sink(spare));
            break;
        }
    }
    let last = String::from("last");
    let mut turns = 0;
    let said = loop {
        turns += 1;
        if turns < 3 {
            continue;
        }
        break sink(last);
    };
    println!("{} {}", turns, said);
}

fn down_the_chain(first: Link) -> Vec<String> {
    let mut names = Vec::new();
    let mut current = Some(Box::new(first));
    while let Some(link) = current {
        names.push(link.name);
        current = link.next;
    }
    names
}

fn a_part_at_a_time() {
    let berth = Berth { ship: String::from("Heron"), quay: 4, crew: vec![String::from("Ada")] };
    let ship = berth.ship;
    println!("{} {} {:?}", ship, berth.quay, berth.crew);
    let crew = berth.crew;
    println!("{} {}", crew.len(), berth.quay);

    let mut other = Berth { ship: String::from("Tern"), quay: 9, crew: Vec::new() };
    let old = other.ship;
    other.ship = format!("{} II", old);
    println!("{:?}", other);

    let pair = (String::from("port"), String::from("starboard"));
    let left = pair.0;
    println!("{} {}", left, pair.1);
    let (a, b) = (String::from("fore"), String::from("aft"));
    println!("{} {}", a, b);

    let Berth { ship, crew, .. } = other;
    println!("{} {:?} {}", ship, crew, other.quay);
}

fn looked_at_not_taken() {
    let hail = Some(String::from("ahoy"));
    if let Some(word) = &hail {
        println!("{}", word);
    }
    match &hail {
        Some(word) if word.len() > 2 => println!("long {}", word),
        Some(word) => println!("short {}", word),
        None => println!("silence"),
    }
    match hail {
        Some(ref word) => println!("{}", word.len()),
        None => {}
    }
    println!("{:?} {:?}", hail.as_ref().map(|w| w.len()), hail.as_deref());
    println!("{}", hail.is_some());
    let _ = hail;
    println!("{:?}", hail);

    let signal = Signal::Lamp { colour: String::from("green"), flashes: 3 };
    match signal {
        Signal::Flag(ref name) => println!("flag {}", name),
        Signal::Lamp { flashes, .. } => println!("{} flashes", flashes),
        Signal::Quiet => println!("quiet"),
    }
    println!("{:?}", signal);
    for s in [Signal::Flag(String::from("red")), Signal::Quiet] {
        if let Signal::Flag(name) = &s {
            println!("{}", name);
        }
        println!("{:?}", s);
    }
}

fn copies_are_not_moves() {
    let tide = Tide { hour: 6, metres: 4.2 };
    let same = tide;
    let again = tide;
    println!("{:?} {} {}", tide, same == again, same.metres);

    let order = 3.cmp(&5);
    let kept = order;
    println!("{:?} {:?} {}", order, kept.reverse(), order == Ordering::Less);
    println!("{:?} {}", order.then(Ordering::Greater), order.is_lt());

    let maybe = Some(7);
    let first = maybe.unwrap_or(0);
    let second = maybe.map(|n| n + 1);
    println!("{} {:?} {:?}", first, second, maybe);

    let fine: Result<u32, char> = Ok(2);
    println!("{:?} {:?} {}", fine.ok(), fine.err(), fine.unwrap_or(9));

    let word = "shoal";
    let other = word;
    println!("{} {}", word, other);
    let whole = String::from("fathom");
    let part = &whole;
    let also = part;
    println!("{} {} {}", part, also, peek(part));

    let spot = (1, 'x', 2.5);
    let there = spot;
    println!("{:?} {:?}", spot, there);
    let nums = [1, 2, 3];
    let more = nums;
    println!("{:?} {:?}", nums, more);

    let double = |n: u32| n * 2;
    let twice = double;
    println!("{} {}", double(4), twice(5));
    let pick: fn(String) -> usize = sink;
    let same_pick = pick;
    println!("{} {}", pick(String::from("ab")), same_pick(String::from("abc")));
}

fn cloned_first() {
    let name = String::from("Gannet");
    println!("{}", sink(name.clone()));
    let list = vec![3, 4];
    let total = tally(list.clone()) + tally(list.to_vec());
    println!("{} {} {:?}", name, total, list);
    let shared = Rc::new(String::from("pilot"));
    let also = Rc::clone(&shared);
    let third = shared.clone();
    println!("{} {} {} {}", shared, also, third, Rc::strong_count(&shared));
    let berth = Berth { ship: name.clone(), quay: 1, crew: vec![name.clone()] };
    let twin = berth.clone();
    println!("{:?} {}", twin, berth.ship);
}

fn a_new_one_each_time() {
    let name = String::from("Skua");
    let name = name;
    let name = sink(name);
    println!("{}", name);
    for n in 0..2 {
        let line = format!("line {}", n);
        println!("{}", sink(line));
    }
    let mut made = Vec::new();
    let mut n = 0;
    while n < 2 {
        let part = vec![n];
        made.push(part);
        n += 1;
    }
    println!("{:?}", made);
}

fn or_else_it_ends(words: Vec<String>) -> usize {
    let mut seen = 0;
    let mut rest = words.into_iter();
    loop {
        let word = match rest.next() {
            Some(word) => word,
            None => break,
        };
        seen += sink(word);
    }
    let late: Option<String> = None;
    let Some(text) = late else {
        return seen;
    };
    sink(text)
}

fn decided_later(calm: bool) {
    let report;
    if calm {
        report = String::from("calm");
    } else {
        report = String::from("rough");
    }
    println!("{}", report);
    let count: u32;
    let mut log;
    count = 2;
    log = Vec::new();
    log.push(count);
    println!("{:?}", log);
}

fn lent_to_a_closure() {
    let name = String::from("Fulmar");
    let shout = || println!("{}!", name);
    shout();
    shout();
    println!("{}", name);

    let mut count = 0;
    let mut bump = || count += 1;
    bump();
    bump();
    println!("{}", count);

    let depth = 12;
    let deeper = move |by: u32| depth + by;
    println!("{} {}", deeper(3), depth);

    let cargo = vec![String::from("tea"), String::from("salt")];
    let lengths: Vec<usize> = cargo.iter().map(|c| c.len()).collect();
    let longest = cargo.iter().max_by_key(|c| c.len());
    println!("{:?} {:?} {:?}", lengths, longest, cargo);

    let owner = String::from("the master");
    let keep = move || owner.len();
    println!("{} {}", keep(), keep());
}

fn borrowed_all_along() {
    let crew = vec![String::from("Bo"), String::from("Cy")];
    for hand in &crew {
        print!("{} ", hand);
    }
    for hand in crew.iter() {
        print!("{} ", hand.len());
    }
    for hand in crew.clone() {
        print!("{} ", sink(hand));
    }
    println!("{}", crew.len());

    let mut ledger: HashMap<String, u32> = HashMap::new();
    let key = String::from("rope");
    ledger.insert(key.clone(), 3);
    *ledger.entry(key).or_insert(0) += 1;
    let key = String::from("rope");
    println!("{:?} {}", ledger.get(&key), ledger.contains_key(&key));

    let mut slot = Some(String::from("anchor"));
    let taken = slot.take();
    println!("{:?} {:?}", taken, slot);
    slot = taken;
    let was = std::mem::replace(&mut slot, None);
    println!("{:?} {:?}", was, slot);
    let mut text = String::from("ebb");
    let before = std::mem::take(&mut text);
    println!("{:?} {:?}", before, text);

    let mut it = crew.iter();
    let first = it.next();
    let any_long = it.any(|hand| hand.len() > 5);
    let left = it.count();
    println!("{:?} {} {}", first, any_long, left);
}

fn into_and_out_of_a_box() {
    let boxed = Box::new(String::from("ballast"));
    let inside = *boxed;
    println!("{}", inside);
    let boxed = Box::new(Berth { ship: String::from("Dunlin"), quay: 2, crew: Vec::new() });
    let quay = boxed.quay;
    let whole = *boxed;
    println!("{} {}", quay, whole.ship);
}

fn the_rest_stays(base: Berth) -> Berth {
    let moved = Berth { quay: 7, ..base };
    println!("{}", base.quay);
    let tide = Tide { hour: 1, metres: 0.5 };
    let later = Tide { hour: 2, ..tide };
    println!("{:?} {:?}", tide, later);
    moved
}

fn whichever_it_was(signal: Signal) -> usize {
    // each of the two patterns takes the text out of a different variant
    let said = match signal {
        Signal::Flag(text) | Signal::Lamp { colour: text, .. } => sink(text),
        Signal::Quiet => 0,
    };
    let sides = (Some(String::from("port")), Some(String::from("starboard")));
    if let (Some(side), _) | (_, Some(side)) = sides {
        return said + sink(side);
    }
    said
}

fn only_one_way_to_be() -> u32 {
    // a `Sole` is always a `Buoy`: there is nothing to read to find that out
    let sole = Sole::Buoy(String::from("north"), 4);
    let Sole::Buoy(name, _) = sole;
    println!("{}", sink(name));
    match sole {
        Sole::Buoy(_, number) => number,
    }
}

fn asked_before_it_is_taken(word: String) -> usize {
    match word {
        long if long.len() > 5 => sink(long) * 2,
        short => sink(short),
    }
}

fn never_got_to(early: bool) -> usize {
    // what the code cannot get to is not looked at
    let hail = String::from("ahoy");
    let said = sink(hail);
    if early {
        return said;
        println!("{}", hail);
    }
    if said > 100 {
        panic!("too long a hail");
        println!("{}", hail);
    }
    loop {
        if said > 3 {
            return said * 2;
        } else {
            return 0;
        }
        println!("{}", hail);
    }
}

fn settled_in_the_asking(calm: bool) -> usize {
    let hail = String::from("ahoy");
    if calm && sink(hail) > 2 {
        return 1;
    }
    let word = String::from("avast");
    if !calm || peek(&word) > 9 {
        println!("{}", sink(word));
    } else {
        println!("{}!", sink(word));
    }
    let mut line = String::from("warp");
    let mut hauls = 0;
    while hauls < 3 && !line.is_empty() {
        hauls += 1;
        let old = line;
        line = old[1..].to_string();
    }
    hauls + line.len()
}

// The right of an `&&` is come to only where the left of it held, and the
// right of an `||` only where the left did not. So what the right side sets
// is set wherever the whole of an `&&` held, and wherever an `||` did not.

fn set_where_both_held(calm: bool) -> usize {
    let hail;
    if calm && {
        hail = String::from("heave to");
        true
    } {
        return peek(&hail);
    }
    0
}

fn set_where_neither_held(calm: bool) -> usize {
    let hail;
    if calm || {
        hail = String::from("stand by");
        false
    } {
        return 0;
    }
    peek(&hail)
}

fn set_where_not_either_held(calm: bool) -> usize {
    let hail;
    if !(calm || {
        hail = String::from("lie to");
        false
    }) {
        return peek(&hail);
    }
    0
}

fn set_where_all_three_held(calm: bool, clear: bool) -> usize {
    let hail;
    if calm && clear && {
        hail = String::from("cast off");
        true
    } {
        return peek(&hail);
    }
    0
}

fn asked_about_once_the_middle_has_set_it(calm: bool) -> usize {
    // (the last of three is come to where the first two held)
    let hail;
    if calm && {
        hail = String::from("way enough");
        true
    } && peek(&hail) > 3 {
        return peek(&hail);
    }
    0
}

fn asked_about_once_the_middle_has_failed(calm: bool) -> usize {
    // (... and the last of these where neither of the first two did)
    let hail;
    if calm || {
        hail = String::from("hold water");
        false
    } || peek(&hail) > 30 {
        return 1;
    }
    peek(&hail)
}

fn given_again_where_both_held(calm: bool) -> usize {
    let mut hail = String::from("belay");
    let before = sink(hail);
    if calm && {
        hail = String::from("make fast");
        true
    } {
        return before + peek(&hail);
    }
    before
}

fn set_each_time_it_is_asked(calm: bool) -> usize {
    let mut hail;
    let mut pulls = 0;
    while pulls < 2 && {
        hail = String::from("oars");
        calm
    } {
        pulls += peek(&hail);
    }
    pulls
}

fn never_past_the_asking(calm: bool, hail: String) -> usize {
    // where the asking itself leaves, what follows it is never come to
    let length = sink(hail);
    if calm && (return length) {
        return peek(&hail);
    }
    1
}

// An arm that asks something is only lent what it binds until the answer is
// yes. So the asking can look at the place that the arm will take from; and
// where the answer is no, the next arm finds it whole.

fn asked_by_an_arm_before_it_takes(calm: bool) -> usize {
    let berths = (String::from("port"), String::from("starboard"));
    match berths {
        (near, _) if peek(&berths.0) > 9 => sink(near),
        (near, far) if calm && peek(&near) < peek(&far) => sink(far),
        _ => peek(&berths.0) + peek(&berths.1),
    }
}

fn set_by_what_an_arm_asks(depth: Option<usize>, calm: bool) -> usize {
    let hail;
    match depth {
        Some(fathoms) if calm && {
            hail = String::from("by the mark");
            fathoms > 1
        } => peek(&hail),
        _ => 0,
    }
}

fn asked_each_time_round(calm: bool) -> usize {
    let mut total = 0;
    for _ in 0..2 {
        let berths = (String::from("fore"), String::from("aft"));
        match berths {
            (near, _) if peek(&near) > 2 && calm => total += sink(near),
            _ => {}
        }
    }
    total
}

fn once_each<F: FnOnce() -> usize>(f: F) -> usize {
    f()
}

fn again_and_again<F: Fn() -> usize>(f: F) -> usize {
    f() + f()
}

fn as_often_as_wanted<F: FnOnce() -> usize + Copy>(f: F) -> usize {
    f() + f()
}

fn by_reference(f: &dyn Fn() -> usize) -> usize {
    let same = f;
    f() + same()
}

fn lent_on<F: Fn() -> usize>(f: F) -> usize {
    let lent = &f;
    lent() + f()
}

fn tally_up<F: FnMut() -> usize>(f: &mut F) -> usize {
    f() + f()
}

fn closures_used_again() {
    // one that only looks at what it took is Copy, and so is one that took a copy
    let name = String::from("Gannet");
    let length = || name.len();
    let same = length;
    let third = length;
    println!("{} {} {}", length(), same(), third());
    let depth = 7;
    let deeper = move || depth + 1;
    let also = deeper;
    println!("{} {} {}", deeper(), also(), again_and_again(deeper));

    // one that gives away what it took, called once on each of two ways
    let cargo = String::from("coal");
    let unload = move || sink(cargo);
    let weight = if name.len() > 3 { unload() } else { unload() + 1 };
    println!("{}", weight);

    // and one made afresh on every turn
    for turn in 0..2 {
        let note = format!("turn {}", turn);
        let post = move || sink(note);
        println!("{}", once_each(post));
    }

    // an `Fn` can give away what is its own, or a copy of what it took
    let flag = String::from("ensign");
    println!("{}", again_and_again(|| sink(flag.clone())));
    println!(
        "{}",
        again_and_again(|| {
            let made = String::from("made here");
            sink(made)
        })
    );
    println!("{}", again_and_again(move || flag.len()));

    // what an Option, a Result or the entry of a map calls, it calls once
    let spare = String::from("spare");
    let found: Option<usize> = None;
    println!("{}", found.unwrap_or_else(|| sink(spare)));
    let hail = String::from("hail");
    let heard = Some(2).map(|n| n + sink(hail));
    println!("{:?}", heard);
    let mut log: HashMap<String, String> = HashMap::new();
    let entry = String::from("first watch");
    log.entry(String::from("eight bells")).or_insert_with(|| entry);
    println!("{:?}", log);

    println!("{} {}", as_often_as_wanted(|| 4), by_reference(&|| 5));
    println!("{}", lent_on(|| 6));

    // a function is Copy, whatever name it goes by
    let double: fn(usize) -> usize = |n| n * 2;
    let twice = double;
    println!("{} {}", double(2), twice(3));

    // one that counts can be lent, and called again afterwards
    let mut pulls = 0;
    let mut pull = || {
        pulls += 1;
        pulls
    };
    let first = tally_up(&mut pull);
    println!("{} {}", first, pull());
}

fn both<T: Clone>(one: T) -> (T, T) {
    (one.clone(), one)
}

// a constant is written out again wherever it is named

const SPARE: String = String::new();
const NO_WORD: Option<String> = None;

fn a_constant_as_often_as_wanted() -> usize {
    let first = SPARE;
    let second = SPARE;
    let third = NO_WORD;
    let fourth = NO_WORD;
    sink(first) + sink(second) + third.map_or(0, sink) + fourth.map_or(1, sink)
}

fn thrown_away_where_it_is() -> usize {
    // neither of these takes the word
    let word = String::from("fender");
    _ = word;
    let _ = word;
    peek(&word) + sink(word)
}

fn past_the_way_out(word: &String) -> usize {
    // what cannot be moved out is not, where the code never gets
    return word.len();
    let taken = *word;
    taken.len()
}

fn round_for_ever(word: String) -> usize {
    // (never called.) Nothing comes after a loop that nothing leaves
    let length = sink(word);
    loop {
        println!("still {}", length);
    }
    sink(word)
}

fn set_on_the_only_way_that_comes_back(becalmed: bool) -> usize {
    // nothing is known of what a loop that nothing leaves would leave behind
    let word;
    if becalmed {
        loop {
            println!("still becalmed");
        }
    } else {
        word = String::from("under way");
    }
    word.len()
}

fn set_just_before_the_way_out() -> usize {
    // a loop is left by its `break`s, and by nothing else
    let mut casts = 0;
    let word;
    loop {
        casts += 1;
        if casts > 2 {
            word = String::from("landfall");
            break;
        }
    }
    word.len() + casts
}

// closures

fn a_counter_handed_on() -> u32 {
    // it took a number, and writes to its own: it is Copy
    let mut count = 0;
    let bump = move || {
        count += 1;
        count
    };
    let mut first = bump;
    let _spare = bump;
    first() + first()
}

fn given_away_inside_each_time() -> usize {
    let stow = || {
        let word = String::from("cleat");
        sink(word)
    };
    stow() + stow()
}

struct Lamp {
    oil: u32,
    name: String,
}

impl Drop for Lamp {
    fn drop(&mut self) {
        println!("{} out", self.name);
    }
}

fn a_number_out_of_what_drops() -> u32 {
    // a copy of the number is all the closure takes: the lamp stays
    let lamp = Lamp { oil: 6, name: String::from("riding light") };
    let burn = move || lamp.oil + 1;
    burn() + lamp.name.len() as u32
}

// Copy, if what it is made of is

#[derive(Clone, Copy)]
struct Pennant<T> {
    colour: T,
    hoists: u32,
}

fn colour() -> impl Copy {
    7u8
}

fn a_pennant_of_something_copy() -> u32 {
    let pennant = Pennant { colour: colour(), hoists: 2 };
    let fore = pennant;
    let aft = pennant;
    fore.hoists + aft.hoists + pennant.hoists
}

use std::fmt::Write;

fn written_to_twice() -> String {
    let mut log = String::new();
    write!(log, "ebb").unwrap();
    write!(log, " and flow").unwrap();
    log
}

fn asked_about_where_it_is() -> bool {
    let found = Some(String::from("capstan"));
    let long = matches!(found, Some(ref word) if word.len() > 4);
    long && found.map_or(0, sink) > 4
}

// arrays

fn numbers_by_place_and_by_number(which: usize) -> u32 {
    let depths = [4u32, 9];
    let [first, _] = depths;
    depths[which] + first
}

fn a_row_made_whole_again(which: usize) -> usize {
    let mut row = [String::from("port"), String::from("starboard")];
    let [first, _] = row;
    row = [first, String::from("midships")];
    row[which].len()
}

fn main() {
    given_again();
    given_again_on_both_sides(true);
    given_again_on_both_sides(false);
    println!("{}", gone_only_where_it_ends(false));
    println!("{}", gone_only_where_it_ends(true));
    once_round_the_loop();
    let chain = Link {
        name: String::from("bow"),
        next: Some(Box::new(Link { name: String::from("stern"), next: None })),
    };
    println!("{:?}", down_the_chain(chain));
    a_part_at_a_time();
    looked_at_not_taken();
    copies_are_not_moves();
    cloned_first();
    a_new_one_each_time();
    println!("{}", or_else_it_ends(vec![String::from("lee"), String::from("windward")]));
    decided_later(true);
    decided_later(false);
    lent_to_a_closure();
    borrowed_all_along();
    into_and_out_of_a_box();
    let berth = Berth { ship: String::from("Wren"), quay: 3, crew: vec![String::from("Di")] };
    println!("{:?}", the_rest_stays(berth));
    println!("{}", whichever_it_was(Signal::Flag(String::from("blue peter"))));
    println!("{}", whichever_it_was(Signal::Lamp { colour: String::from("green"), flashes: 2 }));
    println!("{}", whichever_it_was(Signal::Quiet));
    println!("{}", only_one_way_to_be());
    println!(
        "{} {}",
        asked_before_it_is_taken(String::from("halyard")),
        asked_before_it_is_taken(String::from("stay"))
    );
    println!("{} {}", never_got_to(true), never_got_to(false));
    println!("{} {}", settled_in_the_asking(true), settled_in_the_asking(false));
    closures_used_again();
    println!("{:?} {:?}", both(String::from("echo")), both(5));
    println!("{}", a_constant_as_often_as_wanted());
    println!("{}", thrown_away_where_it_is());
    println!("{}", past_the_way_out(&String::from("gangway")));
    println!("{} {}", set_where_both_held(true), set_where_both_held(false));
    println!("{} {}", set_where_neither_held(true), set_where_neither_held(false));
    println!("{} {}", set_where_not_either_held(true), set_where_not_either_held(false));
    println!("{} {}", set_where_all_three_held(true, true), set_where_all_three_held(true, false));
    println!("{} {}", asked_about_once_the_middle_has_set_it(true), asked_about_once_the_middle_has_set_it(false));
    println!("{} {}", asked_about_once_the_middle_has_failed(true), asked_about_once_the_middle_has_failed(false));
    println!("{} {}", given_again_where_both_held(true), given_again_where_both_held(false));
    println!("{} {}", set_each_time_it_is_asked(true), set_each_time_it_is_asked(false));
    println!("{} {}", never_past_the_asking(true, String::from("lee")), never_past_the_asking(false, String::from("lee")));
    println!("{} {}", asked_by_an_arm_before_it_takes(true), asked_by_an_arm_before_it_takes(false));
    println!("{} {}", set_by_what_an_arm_asks(Some(4), true), set_by_what_an_arm_asks(Some(4), false));
    println!("{} {}", asked_each_time_round(true), asked_each_time_round(false));
    println!("{}", set_on_the_only_way_that_comes_back(false));
    println!("{}", set_just_before_the_way_out());
    println!("{}", a_counter_handed_on());
    println!("{}", given_away_inside_each_time());
    println!("{}", a_number_out_of_what_drops());
    println!("{}", a_pennant_of_something_copy());
    println!("{}", written_to_twice());
    println!("{}", asked_about_where_it_is());
    println!("{} {}", numbers_by_place_and_by_number(0), numbers_by_place_and_by_number(1));
    println!("{} {}", a_row_made_whole_again(0), a_row_made_whole_again(1));
}
