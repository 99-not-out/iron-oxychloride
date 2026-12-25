// Loans that are made, kept or broken where the other tests do not look.
// Each of these was let through by a checker that had been broken on purpose,
// to see whether any test would notice, until it was written down here.

struct Berth<'a> {
    boat: &'a str,
    depth: usize,
}

struct Pilot<'a> {
    port: &'a str,
    trips: usize,
}

impl<'a> Pilot<'a> {
    fn port_of(&self, other: &Self) -> &'a str {
        if self.trips > 0 {
            self.port
        } else {
            other.port
        }
    }
}

struct Net {
    knots: String,
    floats: u32,
}

struct Sealed<'a> {
    entries: Vec<&'a str>,
}

impl<'a> Sealed<'a> {
    fn seal(&'a mut self) -> usize {
        self.entries.len()
    }
}

impl Drop for Net {
    fn drop(&mut self) {
        self.knots.clear();
    }
}

fn berthed<'a, 'b>(quay: &'a mut Vec<Berth<'b>>, boat: &'b str) -> &'a Berth<'b> {
    quay.push(Berth { boat, depth: boat.len() });
    &quay[0]
}

fn chalked<'a>(slate: &'a mut Vec<&'a str>) -> usize {
    slate.len()
}

fn relayed(signal: impl Fn() -> usize) -> impl Fn() -> usize {
    signal
}

// What is put in a part of a variable, the variable holds.
fn tied_to_a_part() -> usize {
    let mut mooring = ("", 0);
    {
        let rope = String::from("hemp");
        mooring.0 = &rope;
    }
    mooring.1 + mooring.0.len()
}

// A list that is lent for as long as what is in it is lent for good.
fn chalked_for_good() -> usize {
    let mut slate = vec!["ebb"];
    let n = chalked(&mut slate);
    n + slate.len()
}

// What is handed back as "some closure" may be the one that was handed in.
fn relayed_too_far() -> impl Fn() -> usize {
    let tides = vec![1];
    relayed(|| tides.len())
}

// The variable of an `if let` goes where its block ends.
fn hailed_too_late() {
    let mut heard = "";
    let call = Some(String::from("ahoy"));
    if let Some(word) = call {
        heard = &word;
    }
    println!("{}", heard);
}

// Where an arm's question fails, the arms after it are come to.
fn weighed_while_asked(mut catch: Vec<u32>, n: usize) {
    let first = &catch[0];
    match n {
        k if catch.pop() == Some(k as u32) => println!("thrown back"),
        _ => println!("{}", first),
    }
}

// A `continue` leaves the block that it is in, and what is in it goes: on
// that way out of the block, and on no other here.
fn hailed_at_the_next_turn() {
    let mut last: &str = "";
    for hour in 0..3 {
        println!("{}", last);
        last = "";
        let entry = hour.to_string();
        if hour == 1 {
            last = &entry;
            continue;
        }
    }
}

// And it goes round again: what was lent the last time is lent still.
fn bailed_each_time(hold: &mut Vec<u32>) -> usize {
    let mut buckets: Vec<&mut u32> = Vec::new();
    let mut turn = 0;
    loop {
        turn += 1;
        if turn < 3 {
            buckets.push(&mut hold[0]);
            continue;
        }
        break;
    }
    buckets.len()
}

// What a list gives when it is gone over by value holds what the list held.
fn first_ashore() -> usize {
    let ashore;
    {
        let name = String::from("Kittiwake");
        let boats = vec![name.as_str()];
        ashore = boats.into_iter().next().unwrap();
    }
    ashore.len()
}

// A closure that reads a part of one element of an array borrows the array.
fn one_buoy_moved() {
    let mut buoys = [(1, 2), (3, 4)];
    let first = &mut buoys[0].0;
    let next = || buoys[1].1 + 1;
    *first = 2;
    println!("{}", next());
}

// A closure that reads all of a thing and then writes to a part of it
// borrows all of it to write to.
fn counted_then_loaded() {
    let mut decks = (vec![1], vec![2]);
    let mut load = || {
        println!("{:?}", decks);
        decks.0.push(3);
    };
    let aft = &decks.1;
    load();
    println!("{:?}", aft);
}

// So does one that reads a variable and then writes to it.
fn sounded_then_deeper() {
    let mut fathoms = 0;
    let mut sound = || {
        println!("{}", fathoms);
        fathoms += 1;
    };
    let read = &fathoms;
    sound();
    println!("{}", read);
}

// "Some iterator over references" is spoken of as a reference is.
fn our_own_lights(charted: &Vec<u32>) -> impl Iterator<Item = &u32> {
    let ours = vec![charted.len() as u32];
    ours.iter()
}

// `Self` has the lifetimes of the type that it stands for.
fn bound_for_another_port() {
    let home = Pilot { port: "Whitby", trips: 0 };
    let bound;
    {
        let port = String::from("Staithes");
        let other = Pilot { port: &port, trips: 0 };
        bound = home.port_of(&other);
    }
    println!("{}", bound);
}

// What is taken out of a place holds what was in it.
fn hold_emptied() -> usize {
    let landed;
    {
        let fish = String::from("cod");
        let mut hold = vec![fish.as_str()];
        landed = std::mem::take(&mut hold);
    }
    landed.len()
}

// What an iterator gives is put in the list that is extended with it.
fn all_hands() -> usize {
    let mut hands: Vec<&String> = Vec::new();
    {
        let crew = vec![String::from("Mags")];
        hands.extend(crew.iter());
    }
    hands.len()
}

// What is drained out of a list has borrowed the list.
fn unloaded_while_loading() {
    let mut crates = vec![1, 2, 3];
    let ashore = crates.drain(..2);
    crates.push(4);
    println!("{}", ashore.count());
}

// A `move` closure takes a `&mut` that its body goes through.
fn winch_taken_while_turned(winch: &mut Vec<u32>) {
    let first = &mut winch[0];
    let turns = move || winch.len();
    *first += 1;
    println!("{}", turns());
}

// The body of a closure hands back nothing of its own, either.
fn painted_inside() {
    let name = || -> &'static str {
        let paint = String::from("Kittiwake");
        &paint
    };
    println!("{}", name());
}

// What a reference refers to is lent for as long as the reference is.
fn berthed_then_renamed() {
    let mut boat = String::from("Kittiwake");
    let mut quay = Vec::new();
    let berth = berthed(&mut quay, &boat);
    let depth = &berth.depth;
    boat.push('!');
    println!("{}", depth);
}

// A `match` in an arm, whose own arms keep to the lifetime that is wanted.
fn the_light(charted: &str, fog: u8, night: bool) -> &str {
    let ours = String::from("lamp");
    match fog {
        0 => charted,
        _ => match night {
            true => &ours,
            false => charted,
        },
    }
}

// The pattern after an `@` borrows as any other does.
fn whole_and_part() {
    let mut catch = (String::from("cod"), 1);
    let ref all @ (ref kind, _) = catch;
    println!("{}", all.1);
    catch.0.push('!');
    println!("{}", kind);
}

// A variable that is given all of what is matched holds all that it held.
fn both_ropes() -> usize {
    let kept;
    {
        let bow = String::from("bow");
        let stern = String::from("stern");
        let lines = (bow.as_str(), stern.as_str());
        match lines {
            both => kept = both,
        }
    }
    kept.0.len()
}

// What a `for` loop goes round with is used at every turn, whether or not
// what it gives is.
fn netted_while_counted() {
    let mut catch = vec![1, 2];
    for _ in catch.iter() {
        catch.push(0);
    }
}

// A `while let` is left when its pattern fails, and the code goes on.
fn after_the_tide(mut tides: Vec<u32>, mut marks: Vec<u32>) {
    let low = &marks[0];
    let mut rise = 0;
    while let Some(tide) = tides.pop() {
        rise += tide;
    }
    marks.push(rise);
    println!("{}", low);
}

// What is left of an iterator gives what the iterator gave.
fn sighted_and_then_gone() {
    let mut sails = vec![String::from("lug"), String::from("jib")];
    let sighted = sails.iter().filter(|s| s.len() > 2).next();
    sails.clear();
    println!("{:?}", sighted);
}

// `nth` borrows the iterator: it does not take it.
fn hauled_twice() {
    let pots = vec!["crab", "lobster"];
    let mut line = pots.iter();
    let again = &mut line;
    let second = line.nth(1);
    println!("{:?} {:?}", second, again.next());
}

// A closure cannot take a part of what has a `drop` of its own: it takes
// the whole.
fn net_taken_whole() {
    let net = Net { knots: String::from("reef"), floats: 3 };
    let floats = &net.floats;
    let cast = move || net.knots.len();
    println!("{} {}", floats, cast());
}

// A reference to a value in no variable holds what the value does.
fn read_through_a_pair() {
    let mut tide = String::from("ebb");
    let pair = &(1, tide.as_str());
    tide.push('!');
    println!("{}", pair.1);
}

// Each thing that a list gives, when it is gone over by value, holds what
// the list held: of however many lifetimes that is.
fn last_lines_kept() -> usize {
    let mut kept = ("", "");
    {
        let fore = String::from("fore");
        let aft = String::from("aft");
        let lines = vec![(fore.as_str(), aft.as_str())];
        for pair in lines {
            kept = pair;
        }
    }
    kept.0.len() + kept.1.len()
}

// What a method is called on is lent for good too, where it says so.
fn sealed_for_good() -> usize {
    let mut log = Sealed { entries: vec!["calm"] };
    let n = log.seal();
    n + log.entries.len()
}

fn main() {
    println!("{}", tied_to_a_part());
    println!("{}", chalked_for_good());
    println!("{}", relayed_too_far()());
    hailed_too_late();
    weighed_while_asked(vec![1], 1);
    hailed_at_the_next_turn();
    println!("{}", bailed_each_time(&mut vec![1]));
    println!("{}", first_ashore());
    one_buoy_moved();
    counted_then_loaded();
    sounded_then_deeper();
    println!("{}", our_own_lights(&vec![1]).count());
    bound_for_another_port();
    println!("{}", hold_emptied());
    println!("{}", all_hands());
    unloaded_while_loading();
    winch_taken_while_turned(&mut vec![1]);
    painted_inside();
    berthed_then_renamed();
    println!("{}", the_light("north", 0, true));
    whole_and_part();
    println!("{}", both_ropes());
    netted_while_counted();
    after_the_tide(vec![1], vec![2]);
    sighted_and_then_gone();
    hauled_twice();
    net_taken_whole();
    read_through_a_pair();
    println!("{}", last_lines_kept());
    println!("{}", sealed_for_good());
}
