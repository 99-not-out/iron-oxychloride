// A pattern takes a value apart, and what it binds by value is moved out of
// the value: so a pattern is a use of it, and of each part that it binds.
// Where rustc points depends on what the pattern does there. A variable of
// the pattern that is given a value is pointed at itself; but to match a
// value against a variant is to read which variant it is, and to match it
// against a number is to compare it, and for those rustc points at what is
// matched. Every function here is refused once, but for two near the end
// that are refused twice; moved_in_patterns.expected says where, and with
// what words.

struct Hive {
    queen: String,
    frames: Vec<u32>,
    stand: (String, String),
    count: u32,
}

struct Tag(String);

enum Comb {
    Honey(String),
    Brood(String, Vec<u32>),
    Bare,
}

fn sell<T>(_thing: T) {}

fn smoke<T>(_thing: &T) {}

fn label() -> String {
    String::from("clover")
}

fn hive() -> Hive {
    Hive {
        queen: label(),
        frames: vec![3, 4],
        stand: (label(), label()),
        count: 2,
    }
}

// a `let` that takes a value apart

fn both_of_a_pair() {
    let pair = (label(), label());
    sell(pair);
    let (left, right) = pair;
    sell(left);
    sell(right);
}

fn both_of_a_pair_one_to_be_changed() {
    let pair = (label(), label());
    sell(pair);
    let (mut left, right) = pair;
    left.push('s');
    sell(right);
}

fn one_of_a_pair() {
    let pair = (label(), label());
    sell(pair);
    let (left, _) = pair;
    sell(left);
}

fn neither_of_a_pair() {
    let pair = (label(), label());
    sell(pair);
    let (_, _) = pair;
    let _ = pair;
    smoke(&pair);
}

fn one_of_a_pair_that_went_from_a_hive() {
    let h = hive();
    sell(h.stand);
    let (near, _) = h.stand;
    sell(near);
}

fn the_part_that_went() {
    let h = hive();
    sell(h.queen);
    let Hive { queen, .. } = h;
    sell(queen);
}

fn out_of_a_tag_whose_text_went() {
    let tag = Tag(label());
    sell(tag.0);
    let Tag(text) = tag;
    sell(text);
}

fn a_number_of_a_hive_that_went() {
    let h = hive();
    sell(h);
    let Hive { count, .. } = h;
    sell(count);
}

fn two_parts_of_a_hive_that_went() {
    let h = hive();
    sell(h);
    let Hive { queen, frames, .. } = h;
    sell(queen);
    sell(frames);
}

fn by_reference() {
    let name = label();
    sell(name);
    let ref kept = name;
    smoke(kept);
}

fn out_of_an_array() {
    let row = [label(), label()];
    sell(row);
    let [first, _] = row;
    sell(first);
}

fn a_part_twice() {
    let h = hive();
    let Hive { queen, .. } = h;
    sell(queen);
    let Hive { queen: again, .. } = h;
    sell(again);
}

// `if let`

fn what_an_option_holds() {
    let found = Some(label());
    sell(found);
    if let Some(name) = found {
        sell(name);
    }
}

fn whether_an_option_holds_anything() {
    let found = Some(label());
    sell(found);
    if let Some(_) = found {
        sell(1);
    }
}

fn the_whole_of_it_by_a_name() {
    let found = Some(label());
    sell(found);
    if let whole = found {
        sell(whole);
    }
}

fn the_whole_of_it_and_which_it_is() {
    let found = Some(label());
    sell(found);
    if let whole @ Some(_) = found {
        sell(whole);
    }
}

fn what_a_comb_holds_twice() {
    let comb = Comb::Honey(label());
    if let Comb::Honey(jar) = comb {
        sell(jar);
    }
    if let Comb::Honey(jar) = comb {
        sell(jar);
    }
}

fn one_thing_a_comb_holds_and_then_the_other() {
    let comb = Comb::Brood(label(), vec![1]);
    if let Comb::Brood(queen, _) = comb {
        sell(queen);
    }
    if let Comb::Brood(_, cells) = comb {
        sell(cells);
    }
}

fn both_things_a_comb_holds() {
    let comb = Comb::Brood(label(), vec![1]);
    sell(comb);
    if let Comb::Brood(queen, cells) = comb {
        sell(queen);
        sell(cells);
    }
}

fn inside_a_pair() {
    let pair = (Some(label()), 3);
    sell(pair.0);
    if let (Some(name), _) = pair {
        sell(name);
    }
}

fn which_it_is_inside_a_pair() {
    let pair = (Some(label()), 3);
    sell(pair.0);
    if let (Some(_), _) = pair {
        sell(2);
    }
}

fn by_reference_inside_an_option() {
    let found = Some(label());
    sell(found);
    if let Some(ref name) = found {
        smoke(name);
    }
}

fn compared_with_a_number() {
    let count: u32;
    if let 0 = count {
        sell(3);
    }
}

fn through_a_borrow() {
    let found = Some(label());
    sell(found);
    if let Some(name) = &found {
        smoke(name);
    }
}

// `match`

fn in_an_arm() {
    let found = Some(label());
    sell(found);
    match found {
        Some(name) => sell(name),
        None => {}
    }
}

fn which_arm() {
    let found = Some(label());
    sell(found);
    match found {
        Some(_) => sell(1),
        None => {}
    }
}

fn the_whole_of_it_in_an_arm() {
    let found = Some(label());
    sell(found);
    match found {
        whole => sell(whole),
    }
}

fn which_comb_after_a_part_went() {
    let comb = Comb::Honey(label());
    if let Comb::Honey(jar) = comb {
        sell(jar);
    }
    match comb {
        Comb::Bare => sell(0),
        _ => sell(1),
    }
}

fn by_reference_in_an_arm() {
    let found = Some(label());
    sell(found);
    match found {
        Some(ref name) => smoke(name),
        None => {}
    }
}

fn a_number_of_a_pair_that_went() {
    let pair = (label(), 3);
    sell(pair);
    match pair.1 {
        3 => sell(1),
        _ => sell(2),
    }
}

fn a_number_never_given() {
    let count: u32;
    match count {
        0 => sell(1),
        _ => sell(2),
    }
}

fn either_of_two_combs() {
    let comb = Comb::Honey(label());
    sell(comb);
    match comb {
        Comb::Honey(name) | Comb::Brood(name, _) => sell(name),
        Comb::Bare => {}
    }
}

fn a_pair_made_of_what_went() {
    let name = label();
    let other = label();
    sell(name);
    match (name, other) {
        (a, b) => {
            sell(a);
            sell(b);
        }
    }
}

fn what_a_box_holds() {
    let boxed = Box::new(Comb::Honey(label()));
    drop(boxed);
    match *boxed {
        Comb::Honey(jar) => sell(jar),
        _ => {}
    }
}

fn in_a_guard() {
    let name = label();
    sell(name);
    match 3 {
        n if name.len() == n => sell(n),
        _ => {}
    }
}

// an arm is looked at even where an arm before it takes whatever comes, and
// so it never runs; and so is an `else` that the pattern leaves nothing for

fn in_an_arm_that_never_runs() {
    let name = label();
    sell(name);
    match 3 {
        _ => {}
        4 => smoke(&name),
    }
}

fn bound_by_an_arm_that_never_runs() {
    let found = Some(label());
    sell(found);
    match found {
        _ => {}
        Some(name) => sell(name),
    }
}

fn asked_which_by_an_arm_that_never_runs() {
    let found = Some(label());
    sell(found);
    match found {
        _ => {}
        Some(_) => {}
    }
}

fn compared_by_an_arm_that_never_runs() {
    let pair = (label(), 3);
    sell(pair);
    match pair {
        (_, _) => {}
        (_, 3) => {}
    }
}

fn where_an_if_let_always_matches() {
    let name = label();
    sell(name);
    if let count = 3 {
        sell(count);
    } else {
        smoke(&name);
    }
}

fn where_a_let_always_matches() {
    let name = label();
    sell(name);
    let count = 3 else {
        smoke(&name);
        return;
    };
    sell(count);
}

// loops

fn while_there_is_one() {
    let mut found = Some(label());
    sell(found);
    while let Some(name) = found {
        sell(name);
        found = None;
    }
}

fn the_same_one_every_turn() {
    let found = Some(label());
    while let Some(name) = found {
        sell(name);
    }
}

fn each_of_what_went() {
    let names = vec![label(), label()];
    sell(names);
    for name in names {
        sell(name);
    }
}

fn each_pair_taken_apart() {
    let kept = label();
    for (left, _) in vec![(label(), 1)] {
        sell(left);
        sell(kept);
    }
}

// `matches!`

fn asked_which_it_is() -> bool {
    let found = Some(label());
    sell(found);
    matches!(found, Some(_))
}

// one of two patterns took its part, and which it was is not known afterwards

fn either_of_two_combs_and_then_one_of_them() {
    let comb = Comb::Honey(label());
    match comb {
        Comb::Honey(name) | Comb::Brood(name, _) => sell(name),
        Comb::Bare => {}
    }
    if let Comb::Honey(name) = comb {
        sell(name);
    }
}

// an array that a pattern took something out of, asked for an element by
// number: that reads the array

struct Rack {
    rows: [String; 2],
}

fn an_element_by_number(which: usize) {
    let row = [label(), label()];
    let [first, _] = row;
    smoke(&row[which]);
    sell(first);
}

fn an_element_given_a_value(which: usize) {
    let mut row = [label(), label()];
    let [first, _] = row;
    row[which] = label();
    sell(first);
}

fn an_element_of_a_rack(rack: Rack, which: usize) -> usize {
    let [first, _] = rack.rows;
    sell(first);
    rack.rows[which].len()
}

fn a_number_of_an_element(which: usize) -> u32 {
    let row = [(label(), 1), (label(), 2)];
    let [(name, _), _] = row;
    sell(name);
    row[which].1
}

fn an_element_taken_by_number(which: usize) {
    let row = [label(), label()];
    let [first, _] = row;
    sell(first);
    sell(row[which]);
}

fn main() {
    both_of_a_pair();
    both_of_a_pair_one_to_be_changed();
    one_of_a_pair();
    neither_of_a_pair();
    one_of_a_pair_that_went_from_a_hive();
    the_part_that_went();
    out_of_a_tag_whose_text_went();
    a_number_of_a_hive_that_went();
    two_parts_of_a_hive_that_went();
    by_reference();
    out_of_an_array();
    a_part_twice();
    what_an_option_holds();
    whether_an_option_holds_anything();
    the_whole_of_it_by_a_name();
    the_whole_of_it_and_which_it_is();
    what_a_comb_holds_twice();
    one_thing_a_comb_holds_and_then_the_other();
    both_things_a_comb_holds();
    inside_a_pair();
    which_it_is_inside_a_pair();
    by_reference_inside_an_option();
    compared_with_a_number();
    through_a_borrow();
    in_an_arm();
    which_arm();
    the_whole_of_it_in_an_arm();
    which_comb_after_a_part_went();
    by_reference_in_an_arm();
    a_number_of_a_pair_that_went();
    a_number_never_given();
    either_of_two_combs();
    a_pair_made_of_what_went();
    what_a_box_holds();
    in_a_guard();
    in_an_arm_that_never_runs();
    bound_by_an_arm_that_never_runs();
    asked_which_by_an_arm_that_never_runs();
    compared_by_an_arm_that_never_runs();
    where_an_if_let_always_matches();
    where_a_let_always_matches();
    while_there_is_one();
    the_same_one_every_turn();
    each_of_what_went();
    each_pair_taken_apart();
    asked_which_it_is();
    either_of_two_combs_and_then_one_of_them();
    an_element_by_number(1);
    an_element_given_a_value(1);
    an_element_of_a_rack(Rack { rows: [label(), label()] }, 1);
    a_number_of_an_element(1);
    an_element_taken_by_number(1);
}
