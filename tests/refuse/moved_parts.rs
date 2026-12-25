// Part of a value can be moved out and the rest left: but then the whole of
// it is no longer there to use, and nor is the part. Every function here is
// refused for that; rustc's errors are in moved_parts.expected.

#[derive(Debug)]
struct Hold {
    grain: Vec<u32>,
    tag: String,
    deck: u8,
}

#[derive(Debug)]
struct Vessel {
    name: String,
    hold: Hold,
}

#[derive(Debug)]
enum Load {
    Crates(Vec<u32>),
    Barrel { of: String, litres: u32 },
    Empty,
}

fn unload(grain: Vec<u32>) -> usize {
    grain.len()
}

fn scrap(hold: Hold) -> u8 {
    hold.deck
}

fn fresh() -> Hold {
    Hold { grain: vec![3, 1], tag: String::from("north"), deck: 2 }
}

fn then_the_whole() {
    let hold = fresh();
    let grain = hold.grain;
    println!("{:?} {:?}", grain, hold);
}

fn then_the_whole_given() {
    let hold = fresh();
    let tag = hold.tag;
    println!("{} {}", tag, scrap(hold));
}

fn then_the_same_part() {
    let hold = fresh();
    unload(hold.grain);
    println!("{:?}", hold.grain);
}

fn one_of_a_pair() {
    let pair = (String::from("ebb"), String::from("flow"));
    let first = pair.0;
    let both = pair;
    println!("{} {:?}", first, both);
}

fn the_same_one_of_a_pair() {
    let pair = (String::from("high"), 4);
    let word = pair.0;
    println!("{} {}", word, pair.0);
}

fn taken_apart() {
    let hold = fresh();
    let Hold { tag, .. } = hold;
    println!("{} {:?}", tag, hold);
}

fn taken_by_if_let() {
    let load = Load::Crates(vec![1, 2]);
    if let Load::Crates(crates) = load {
        unload(crates);
    }
    println!("{:?}", load);
}

fn taken_by_an_arm() {
    let load = Load::Barrel { of: String::from("oil"), litres: 40 };
    match load {
        Load::Barrel { of, litres } => println!("{} {}", of, litres),
        Load::Crates(_) | Load::Empty => println!("dry"),
    }
    println!("{:?}", load);
}

fn taken_whole_by_an_arm() {
    let load = Load::Empty;
    match load {
        Load::Empty => println!("nothing"),
        other => println!("{:?}", other),
    }
    println!("{:?}", load);
}

fn two_levels_down() {
    let vessel = Vessel { name: String::from("Avocet"), hold: fresh() };
    let grain = vessel.hold.grain;
    println!("{:?} {}", grain, scrap(vessel.hold));
}

fn two_levels_down_and_up() {
    let vessel = Vessel { name: String::from("Curlew"), hold: fresh() };
    unload(vessel.hold.grain);
    println!("{} {:?}", vessel.name, vessel);
}

fn the_rest_of_it() {
    let hold = fresh();
    let lower = Hold { deck: 1, ..hold };
    println!("{:?} {}", lower, hold.tag);
}

fn after_it_all_went() {
    let hold = fresh();
    scrap(hold);
    println!("{}", hold.deck);
}

fn written_to_after_it_went() {
    let mut hold = fresh();
    scrap(hold);
    hold.deck = 3;
}

fn half_of_a_tuple() {
    let pair = (vec![1], vec![2]);
    let (left, _) = pair;
    println!("{:?} {:?}", left, pair);
}

fn out_of_an_array() {
    let cells = [String::from("a"), String::from("b")];
    let [first, _] = cells;
    println!("{} {:?}", first, cells);
}

fn through_a_loop() {
    let hold = fresh();
    for sack in hold.grain {
        print!("{} ", sack);
    }
    println!("{:?}", hold);
}

fn by_a_method() {
    let hold = fresh();
    let bytes = hold.tag.into_bytes();
    println!("{:?} {}", bytes, hold.tag);
}

fn out_of_a_box() {
    let boxed = Box::new(fresh());
    let grain = boxed.grain;
    println!("{:?} {:?}", grain, boxed);
}

fn all_of_a_box() {
    let boxed = Box::new(String::from("keel"));
    let inside = *boxed;
    println!("{} {}", inside, boxed);
}

fn bound_and_taken_apart() {
    let hold = fresh();
    let all @ Hold { deck, .. } = hold;
    println!("{:?} {} {:?}", all, deck, hold);
}

fn main() {
    then_the_whole();
    then_the_whole_given();
    then_the_same_part();
    one_of_a_pair();
    the_same_one_of_a_pair();
    taken_apart();
    taken_by_if_let();
    taken_by_an_arm();
    taken_whole_by_an_arm();
    two_levels_down();
    two_levels_down_and_up();
    the_rest_of_it();
    after_it_all_went();
    written_to_after_it_went();
    half_of_a_tuple();
    out_of_an_array();
    through_a_loop();
    by_a_method();
    out_of_a_box();
    all_of_a_box();
    bound_and_taken_apart();
}
