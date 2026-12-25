// What is said under each refusal: where the value went, and why it could
// not be used again afterwards. moved_notes.expected has rustc's errors for
// this program, as for the others; moved_notes.said has every word clrust
// says of them.

struct Bolt {
    dye: String,
    yards: Vec<u32>,
}

fn sell<T>(_goods: T) {}

fn yarn() -> String {
    String::from("worsted")
}

fn given_away() {
    let skein = yarn();
    let basket = skein;
    println!("{} {}", basket, skein);
}

fn part_given_away() {
    let pair = (yarn(), yarn());
    let warp = pair.0;
    sell(pair);
    sell(warp);
}

fn given_on_either_way(fine: bool) {
    let skein = yarn();
    if fine {
        sell(skein);
    } else {
        let kept = skein;
        sell(kept);
    }
    sell(skein);
}

fn given_on_every_turn() {
    let skein = yarn();
    for _ in 0..2 {
        sell(skein);
    }
}

fn taken_by_a_closure() {
    let skein = yarn();
    let wind = move || sell(skein);
    wind();
    println!("{}", skein.len());
}

fn part_taken_by_a_pattern() {
    let bolt = Bolt { dye: yarn(), yards: vec![3] };
    let Bolt { dye, .. } = bolt;
    sell(dye);
    sell(bolt);
}

fn written_into_after_it_went() {
    let mut bolt = Bolt { dye: yarn(), yards: vec![3] };
    sell(bolt);
    bolt.dye = yarn();
}

fn never_given_a_value() {
    let count: u32;
    println!("{}", count);
}

fn given_a_value_on_one_way(fine: bool) {
    let count: u32;
    if fine {
        count = 4;
    }
    println!("{}", count);
}

fn part_written_before_the_whole() {
    let bolt: Bolt;
    bolt.dye = yarn();
}

fn called_twice() {
    let skein = yarn();
    let wind = move || sell(skein);
    wind();
    wind();
}

fn shown_and_then_given_on_every_turn() {
    let skein = yarn();
    // (the two lines that this is about have numbers of two figures and of
    // three, which are shown in one column: so it matters where in this
    // file they are)
    loop {
        println!("{}", skein);
        sell(skein);
    }
}

fn all_on_one_line() {
    let skein = yarn();
    let basket = skein; sell(skein);
    sell(basket);
}

fn an_rc_given_away() {
    let skein = std::rc::Rc::new(yarn());
    sell(skein);
    sell(skein);
}

fn round_and_round_on_one_line() {
    let skein = yarn();
    loop { println!("{}", skein); sell(skein); }
}

fn a_closure_given_away() {
    let skein = yarn();
    let wind = move || skein.len();
    let other = wind;
    wind();
    other();
}

fn twice_over<T>(goods: T) {
    sell(goods);
    sell(goods);
}

fn both_ends_given_away() {
    let pair = (yarn(), yarn());
    let warp = pair.0;
    let weft = pair.1;
    sell(pair);
    sell((warp, weft));
}

fn an_end_of_a_row_by_number(which: usize) {
    let row = [yarn(), yarn()];
    let [first, _] = row;
    sell(first);
    println!("{}", row[which]);
}

fn main() {
    given_away();
    part_given_away();
    given_on_either_way(true);
    given_on_every_turn();
    taken_by_a_closure();
    part_taken_by_a_pattern();
    written_into_after_it_went();
    never_given_a_value();
    given_a_value_on_one_way(false);
    part_written_before_the_whole();
    called_twice();
    shown_and_then_given_on_every_turn();
    all_on_one_line();
    an_rc_given_away();
    a_closure_given_away();
    twice_over(yarn());
    both_ends_given_away();
    an_end_of_a_row_by_number(1);
    round_and_round_on_one_line();
}
