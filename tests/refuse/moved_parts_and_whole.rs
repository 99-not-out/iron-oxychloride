// Parts of a value have gone; then the whole of it is used, and a part.
// rustc tells one error from another by the moves that it comes of, and of
// two that come of the same moves it reports one, the one about the part. So
// what there is to report hangs on which of the parts that have gone it holds
// against the use of the whole. It keeps a list of the places that a function
// moves out of or gives a value to, in the order that it comes to them, and
// holds the latest of them against the whole. And it comes to the arms of a
// `match` from the last to the first, as far into each as the first call
// there, before it comes to the rest of what they do.
// moved_parts_and_whole.expected has the errors that are left.

struct Clock {
    spring: String,
    chime: Vec<u32>,
    hands: (String, String),
}

enum Wheel {
    Brass(String),
    Steel(String, u32),
    Wood(String),
    Lost,
}

// takes what it is given
fn fit<T>(_part: T) {}

// only looks at it
fn oil<T>(_part: &T) {}

fn wind() {}

fn part() -> String {
    String::from("pinion")
}

fn two_hands() -> (String, String) {
    (part(), part())
}

fn a_clock() -> Clock {
    Clock { spring: part(), chime: vec![4, 4], hands: two_hands() }
}

fn a_wheel() -> Wheel {
    Wheel::Steel(part(), 12)
}

// one after the other

fn both_hands_then_the_pair_and_the_first() {
    let hands = two_hands();
    fit(hands.0);
    fit(hands.1);
    oil(&hands);
    oil(&hands.0);
}

fn both_hands_then_the_pair_and_the_second() {
    let hands = two_hands();
    fit(hands.0);
    fit(hands.1);
    oil(&hands);
    oil(&hands.1);
}

fn the_second_hand_first_then_the_pair_and_each() {
    let hands = two_hands();
    fit(hands.1);
    fit(hands.0);
    oil(&hands);
    oil(&hands.1);
    oil(&hands.0);
}

fn both_hands_then_the_first_and_the_pair() {
    let hands = two_hands();
    fit(hands.0);
    fit(hands.1);
    oil(&hands.0);
    oil(&hands);
}

fn both_hands_then_the_second_and_the_pair() {
    let hands = two_hands();
    fit(hands.0);
    fit(hands.1);
    oil(&hands.1);
    oil(&hands);
}

fn both_hands_then_the_pair_given_away_and_a_hand() {
    let hands = two_hands();
    fit(hands.0);
    fit(hands.1);
    fit(hands);
    oil(&hands.0);
}

fn a_hand_then_the_pair_given_away_and_the_hand() {
    let hands = two_hands();
    fit(hands.0);
    fit(hands);
    oil(&hands.0);
}

// one on each of two ways

fn a_hand_on_each_way_and_the_first(spare: bool) {
    let hands = two_hands();
    if spare {
        fit(hands.0);
    } else {
        fit(hands.1);
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_hand_on_each_way_and_the_second(spare: bool) {
    let hands = two_hands();
    if spare {
        fit(hands.0);
    } else {
        fit(hands.1);
    }
    oil(&hands);
    oil(&hands.1);
}

fn the_second_hand_on_the_first_way_and_the_first(spare: bool) {
    let hands = two_hands();
    if spare {
        fit(hands.1);
    } else {
        fit(hands.0);
    }
    oil(&hands);
    oil(&hands.0);
}

fn the_second_hand_on_the_first_way_and_the_second(spare: bool) {
    let hands = two_hands();
    if spare {
        fit(hands.1);
    } else {
        fit(hands.0);
    }
    oil(&hands);
    oil(&hands.1);
}

// one in each arm of a match: the arms are come to from the last to the first

fn a_hand_in_each_arm_and_the_first(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => fit(hands.0),
        1 => fit(hands.1),
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_hand_in_each_arm_and_the_second(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => fit(hands.0),
        1 => fit(hands.1),
        _ => {}
    }
    oil(&hands);
    oil(&hands.1);
}

fn a_hand_kept_in_each_arm_and_the_first(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => {
            let long = hands.0;
            fit(long)
        }
        1 => {
            let short = hands.1;
            fit(short)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_hand_kept_in_each_arm_and_the_second(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => {
            let long = hands.0;
            fit(long)
        }
        1 => {
            let short = hands.1;
            fit(short)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.1);
}

fn a_hand_in_each_arm_after_a_comparison_and_the_first(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => {
            let _slow = turns > 3;
            fit(hands.0)
        }
        1 => {
            let _slow = turns > 4;
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_hand_in_each_arm_after_a_comparison_and_the_second(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => {
            let _slow = turns > 3;
            fit(hands.0)
        }
        1 => {
            let _slow = turns > 4;
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.1);
}

// but what an arm does after its first call is come to when the arm is, and so is
// what it does after a sum, which may not fit

fn a_hand_in_each_arm_after_a_call_and_the_first(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => {
            wind();
            fit(hands.0)
        }
        1 => {
            wind();
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_hand_in_each_arm_after_a_call_and_the_second(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => {
            wind();
            fit(hands.0)
        }
        1 => {
            wind();
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.1);
}

fn a_hand_in_each_arm_after_a_sum_and_the_first(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => {
            let _more = turns + 1;
            fit(hands.0)
        }
        1 => {
            let _more = turns + 2;
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_hand_in_each_arm_after_a_sum_and_the_second(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => {
            let _more = turns + 1;
            fit(hands.0)
        }
        1 => {
            let _more = turns + 2;
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.1);
}

fn a_hand_in_each_arm_and_the_second_arm_calls_first_and_the_first(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => fit(hands.0),
        1 => {
            wind();
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_hand_in_each_arm_and_the_second_arm_calls_first_and_the_second(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => fit(hands.0),
        1 => {
            wind();
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.1);
}

fn a_hand_in_each_arm_and_the_first_arm_calls_first_and_the_first(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => {
            wind();
            fit(hands.0)
        }
        1 => fit(hands.1),
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_hand_in_each_arm_and_the_first_arm_calls_first_and_the_second(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => {
            wind();
            fit(hands.0)
        }
        1 => fit(hands.1),
        _ => {}
    }
    oil(&hands);
    oil(&hands.1);
}

// what the variants of an enum hold: the wheel is asked which it is, and its name
// is taken

fn a_name_in_each_arm_and_brass_again() {
    let wheel = a_wheel();
    match wheel {
        Wheel::Brass(name) => fit(name),
        Wheel::Steel(name, _) => fit(name),
        Wheel::Wood(name) => fit(name),
        Wheel::Lost => {}
    }
    if let Wheel::Brass(name) = wheel {
        fit(name);
    }
}

fn a_name_in_each_arm_and_steel_again() {
    let wheel = a_wheel();
    match wheel {
        Wheel::Brass(name) => fit(name),
        Wheel::Steel(name, _) => fit(name),
        Wheel::Wood(name) => fit(name),
        Wheel::Lost => {}
    }
    if let Wheel::Steel(name, _) = wheel {
        fit(name);
    }
}

fn a_name_in_each_arm_and_wood_again() {
    let wheel = a_wheel();
    match wheel {
        Wheel::Brass(name) => fit(name),
        Wheel::Steel(name, _) => fit(name),
        Wheel::Wood(name) => fit(name),
        Wheel::Lost => {}
    }
    if let Wheel::Wood(name) = wheel {
        fit(name);
    }
}

fn a_name_in_one_arm_for_all_and_brass_again() {
    let wheel = a_wheel();
    match wheel {
        Wheel::Brass(name) | Wheel::Steel(name, _) | Wheel::Wood(name) => fit(name),
        Wheel::Lost => {}
    }
    if let Wheel::Brass(name) = wheel {
        fit(name);
    }
}

fn a_name_in_one_arm_for_all_and_steel_again() {
    let wheel = a_wheel();
    match wheel {
        Wheel::Brass(name) | Wheel::Steel(name, _) | Wheel::Wood(name) => fit(name),
        Wheel::Lost => {}
    }
    if let Wheel::Steel(name, _) = wheel {
        fit(name);
    }
}

fn a_name_in_one_arm_for_all_and_wood_again() {
    let wheel = a_wheel();
    match wheel {
        Wheel::Brass(name) | Wheel::Steel(name, _) | Wheel::Wood(name) => fit(name),
        Wheel::Lost => {}
    }
    if let Wheel::Wood(name) = wheel {
        fit(name);
    }
}

// an arm that asks something more takes the name once it has its answer, when
// the arm is come to

fn a_name_in_each_arm_and_the_first_asks_and_brass_again(dry: bool) {
    let wheel = a_wheel();
    match wheel {
        Wheel::Brass(name) if dry => fit(name),
        Wheel::Steel(name, _) => fit(name),
        Wheel::Wood(name) => fit(name),
        _ => {}
    }
    if let Wheel::Brass(name) = wheel {
        fit(name);
    }
}

fn a_name_in_each_arm_and_the_first_asks_and_steel_again(dry: bool) {
    let wheel = a_wheel();
    match wheel {
        Wheel::Brass(name) if dry => fit(name),
        Wheel::Steel(name, _) => fit(name),
        Wheel::Wood(name) => fit(name),
        _ => {}
    }
    if let Wheel::Steel(name, _) = wheel {
        fit(name);
    }
}

fn a_name_in_each_arm_and_the_first_asks_and_wood_again(dry: bool) {
    let wheel = a_wheel();
    match wheel {
        Wheel::Brass(name) if dry => fit(name),
        Wheel::Steel(name, _) => fit(name),
        Wheel::Wood(name) => fit(name),
        _ => {}
    }
    if let Wheel::Wood(name) = wheel {
        fit(name);
    }
}

fn a_name_in_each_arm_and_the_last_asks_and_brass_again(dry: bool) {
    let wheel = a_wheel();
    match wheel {
        Wheel::Brass(name) => fit(name),
        Wheel::Steel(name, _) => fit(name),
        Wheel::Wood(name) if dry => fit(name),
        _ => {}
    }
    if let Wheel::Brass(name) = wheel {
        fit(name);
    }
}

fn a_name_in_each_arm_and_the_last_asks_and_steel_again(dry: bool) {
    let wheel = a_wheel();
    match wheel {
        Wheel::Brass(name) => fit(name),
        Wheel::Steel(name, _) => fit(name),
        Wheel::Wood(name) if dry => fit(name),
        _ => {}
    }
    if let Wheel::Steel(name, _) = wheel {
        fit(name);
    }
}

fn a_name_in_each_arm_and_the_last_asks_and_wood_again(dry: bool) {
    let wheel = a_wheel();
    match wheel {
        Wheel::Brass(name) => fit(name),
        Wheel::Steel(name, _) => fit(name),
        Wheel::Wood(name) if dry => fit(name),
        _ => {}
    }
    if let Wheel::Wood(name) = wheel {
        fit(name);
    }
}

fn a_name_if_it_is_either_of_two_and_brass_again() {
    let wheel = a_wheel();
    if let Wheel::Brass(name) | Wheel::Steel(name, _) = wheel {
        fit(name);
    }
    if let Wheel::Brass(name) = wheel {
        fit(name);
    }
}

fn a_name_if_it_is_either_of_two_and_steel_again() {
    let wheel = a_wheel();
    if let Wheel::Brass(name) | Wheel::Steel(name, _) = wheel {
        fit(name);
    }
    if let Wheel::Steel(name, _) = wheel {
        fit(name);
    }
}

// patterns that always match, and what is put together in one go: in the order
// written

fn both_hands_by_a_pattern_and_the_first() {
    let hands = two_hands();
    let (_long, _short) = hands;
    oil(&hands);
    oil(&hands.0);
}

fn both_hands_by_a_pattern_and_the_second() {
    let hands = two_hands();
    let (_long, _short) = hands;
    oil(&hands);
    oil(&hands.1);
}

fn spring_and_chime_by_a_pattern_and_the_spring() {
    let clock = a_clock();
    let Clock { spring: _spring, chime: _chime, .. } = clock;
    oil(&clock);
    oil(&clock.spring);
}

fn spring_and_chime_by_a_pattern_and_the_chime() {
    let clock = a_clock();
    let Clock { spring: _spring, chime: _chime, .. } = clock;
    oil(&clock);
    oil(&clock.chime);
}

fn chime_and_spring_by_a_pattern_and_the_spring() {
    let clock = a_clock();
    let Clock { chime: _chime, spring: _spring, .. } = clock;
    oil(&clock);
    oil(&clock.spring);
}

fn chime_and_spring_by_a_pattern_and_the_chime() {
    let clock = a_clock();
    let Clock { chime: _chime, spring: _spring, .. } = clock;
    oil(&clock);
    oil(&clock.chime);
}

fn chime_and_spring_in_one_go_and_the_spring() {
    let clock = a_clock();
    fit((clock.chime, clock.spring));
    oil(&clock);
    oil(&clock.spring);
}

fn chime_and_spring_in_one_go_and_the_chime() {
    let clock = a_clock();
    fit((clock.chime, clock.spring));
    oil(&clock);
    oil(&clock.chime);
}

// what a closure takes: in the order the struct has them

fn chime_and_spring_taken_by_a_closure_and_the_spring() {
    let clock = a_clock();
    let strike = move || {
        oil(&clock.chime);
        oil(&clock.spring);
    };
    oil(&clock);
    oil(&clock.spring);
    strike();
}

fn chime_and_spring_taken_by_a_closure_and_the_chime() {
    let clock = a_clock();
    let strike = move || {
        oil(&clock.chime);
        oil(&clock.spring);
    };
    oil(&clock);
    oil(&clock.chime);
    strike();
}

// a part that has gone is found before a part of a part

fn both_hands_then_the_spring_and_the_spring() {
    let clock = a_clock();
    fit(clock.hands.0);
    fit(clock.hands.1);
    fit(clock.spring);
    oil(&clock);
    oil(&clock.spring);
}

fn both_hands_then_the_spring_and_the_hands() {
    let clock = a_clock();
    fit(clock.hands.0);
    fit(clock.hands.1);
    fit(clock.spring);
    oil(&clock);
    oil(&clock.hands);
}

fn both_hands_then_the_spring_and_a_hand() {
    let clock = a_clock();
    fit(clock.hands.0);
    fit(clock.hands.1);
    fit(clock.spring);
    oil(&clock);
    oil(&clock.hands.0);
}

fn the_spring_then_both_hands_and_the_spring() {
    let clock = a_clock();
    fit(clock.spring);
    fit(clock.hands.0);
    fit(clock.hands.1);
    oil(&clock);
    oil(&clock.spring);
}

fn the_spring_then_both_hands_and_the_hands() {
    let clock = a_clock();
    fit(clock.spring);
    fit(clock.hands.0);
    fit(clock.hands.1);
    oil(&clock);
    oil(&clock.hands);
}

fn the_spring_then_both_hands_and_a_hand() {
    let clock = a_clock();
    fit(clock.spring);
    fit(clock.hands.0);
    fit(clock.hands.1);
    oil(&clock);
    oil(&clock.hands.0);
}

// a place is come to where it is given a value, too

fn the_second_hand_set_and_then_both_gone_and_the_first() {
    let mut hands = two_hands();
    hands.1 = part();
    fit(hands.0);
    fit(hands.1);
    oil(&hands);
    oil(&hands.0);
}

fn the_second_hand_set_and_then_both_gone_and_the_second() {
    let mut hands = two_hands();
    hands.1 = part();
    fit(hands.0);
    fit(hands.1);
    oil(&hands);
    oil(&hands.1);
}

fn the_first_hand_gone_and_put_back_and_then_both_gone_and_the_first() {
    let mut hands = two_hands();
    fit(hands.0);
    hands.0 = part();
    fit(hands.1);
    fit(hands.0);
    oil(&hands);
    oil(&hands.0);
}

fn the_first_hand_gone_and_put_back_and_then_both_gone_and_the_second() {
    let mut hands = two_hands();
    fit(hands.0);
    hands.0 = part();
    fit(hands.1);
    fit(hands.0);
    oil(&hands);
    oil(&hands.1);
}

// all of it on one way and a part on the other: the part has gone by both

fn all_or_one_hand_and_then_each_hand(spare: bool) {
    let hands = two_hands();
    if spare {
        fit(hands);
    } else {
        fit(hands.0);
    }
    oil(&hands.0);
    oil(&hands.1);
}

fn one_hand_or_all_and_then_each_hand(spare: bool) {
    let hands = two_hands();
    if spare {
        fit(hands.0);
    } else {
        fit(hands);
    }
    oil(&hands.0);
    oil(&hands.1);
}

fn all_or_one_hand_and_then_the_pair_and_the_hand(spare: bool) {
    let hands = two_hands();
    if spare {
        fit(hands);
    } else {
        fit(hands.0);
    }
    oil(&hands);
    oil(&hands.0);
}

// where a `let` does not match is come to before what follows the `let`

fn a_hand_where_there_are_no_turns_and_the_first(turns: Option<u32>, spare: bool) {
    let hands = two_hands();
    let Some(_turns) = turns else {
        fit(hands.1);
        return;
    };
    fit(hands.0);
    if spare {
        fit(hands.1);
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_hand_where_there_are_no_turns_and_the_second(turns: Option<u32>, spare: bool) {
    let hands = two_hands();
    let Some(_turns) = turns else {
        fit(hands.1);
        return;
    };
    fit(hands.0);
    if spare {
        fit(hands.1);
    }
    oil(&hands);
    oil(&hands.1);
}

// a part that is given a value is there again, though the whole is not: giving it
// one is the mistake, and reading it is none

fn the_spring_put_back_and_looked_at() {
    let mut clock = a_clock();
    fit(clock);
    clock.spring = part();
    oil(&clock.spring);
}

fn the_spring_put_back_and_the_chime_looked_at() {
    let mut clock = a_clock();
    fit(clock);
    clock.spring = part();
    oil(&clock.chime);
}

fn the_spring_put_back_and_given_away_and_looked_at() {
    let mut clock = a_clock();
    fit(clock);
    clock.spring = part();
    fit(clock.spring);
    oil(&clock.spring);
}

fn a_hand_put_back_and_the_clock_looked_at() {
    let mut clock = a_clock();
    fit(clock.hands);
    clock.hands.0 = part();
    oil(&clock);
}

fn a_hand_put_back_and_each_hand_looked_at() {
    let mut clock = a_clock();
    fit(clock.hands);
    clock.hands.0 = part();
    oil(&clock.hands.0);
    oil(&clock.hands.1);
}

fn the_spring_put_back_on_one_way_and_looked_at(spare: bool) {
    let mut clock = a_clock();
    fit(clock);
    if spare {
        clock.spring = part();
    }
    oil(&clock.spring);
}

// what Rust drops ends a stretch as a call does. What is put together out of
// something that has to be dropped has it in a place of its own first, and that
// place is dropped, empty as it is, once the thing is put together

struct Bell {
    note: String,
    weight: u32,
}

// not Copy, and nothing in it to drop
struct Key {
    teeth: u32,
}

// nothing in it to drop, but it has something to do when it goes
struct Pendulum {
    swings: u32,
}

impl Drop for Pendulum {
    fn drop(&mut self) {
        wind();
    }
}

fn a_hand_after_a_pair_with_a_part_in_it_and_the_first(turns: u32) {
    let hands = two_hands();
    let spare = part();
    match turns {
        0 => fit(hands.0),
        1 => {
            let _both = (turns, spare);
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_hand_after_a_pair_with_a_part_in_it_and_the_second(turns: u32) {
    let hands = two_hands();
    let spare = part();
    match turns {
        0 => fit(hands.0),
        1 => {
            let _both = (turns, spare);
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.1);
}

fn a_hand_after_a_row_of_parts_and_the_first(turns: u32) {
    let hands = two_hands();
    let spare = part();
    let part_two = part();
    match turns {
        0 => fit(hands.0),
        1 => {
            let _row = [spare, part_two];
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_hand_after_a_row_of_parts_and_the_second(turns: u32) {
    let hands = two_hands();
    let spare = part();
    let part_two = part();
    match turns {
        0 => fit(hands.0),
        1 => {
            let _row = [spare, part_two];
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.1);
}

fn a_hand_after_a_part_that_may_be_there_and_the_first(turns: u32) {
    let hands = two_hands();
    let spare = part();
    match turns {
        0 => fit(hands.0),
        1 => {
            let _found = Some(spare);
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_hand_after_a_part_that_may_be_there_and_the_second(turns: u32) {
    let hands = two_hands();
    let spare = part();
    match turns {
        0 => fit(hands.0),
        1 => {
            let _found = Some(spare);
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.1);
}

fn a_hand_after_a_wheel_is_named_and_the_first(turns: u32) {
    let hands = two_hands();
    let spare = part();
    match turns {
        0 => fit(hands.0),
        1 => {
            let _wheel = Wheel::Brass(spare);
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_hand_after_a_wheel_is_named_and_the_second(turns: u32) {
    let hands = two_hands();
    let spare = part();
    match turns {
        0 => fit(hands.0),
        1 => {
            let _wheel = Wheel::Brass(spare);
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.1);
}

fn a_hand_after_a_bell_is_cast_and_the_first(turns: u32) {
    let hands = two_hands();
    let spare = part();
    match turns {
        0 => fit(hands.0),
        1 => {
            let _bell = Bell { note: spare, weight: turns };
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_hand_after_a_bell_is_cast_and_the_second(turns: u32) {
    let hands = two_hands();
    let spare = part();
    match turns {
        0 => fit(hands.0),
        1 => {
            let _bell = Bell { note: spare, weight: turns };
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.1);
}

fn a_hand_after_a_pair_with_a_box_in_it_and_the_first(turns: u32) {
    let hands = two_hands();
    let boxed = Box::new(turns);
    match turns {
        0 => fit(hands.0),
        1 => {
            let _both = (boxed, turns);
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_hand_after_a_pair_with_a_box_in_it_and_the_second(turns: u32) {
    let hands = two_hands();
    let boxed = Box::new(turns);
    match turns {
        0 => fit(hands.0),
        1 => {
            let _both = (boxed, turns);
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.1);
}

fn a_hand_after_a_pair_with_what_may_be_a_part_and_the_first(turns: u32) {
    let hands = two_hands();
    let found = Some(part());
    match turns {
        0 => fit(hands.0),
        1 => {
            let _both = (turns, found);
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_hand_after_a_pair_with_what_may_be_a_part_and_the_second(turns: u32) {
    let hands = two_hands();
    let found = Some(part());
    match turns {
        0 => fit(hands.0),
        1 => {
            let _both = (turns, found);
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.1);
}

fn a_hand_after_a_pair_with_a_pendulum_in_it_and_the_first(turns: u32) {
    let hands = two_hands();
    let swing = Pendulum { swings: turns };
    match turns {
        0 => fit(hands.0),
        1 => {
            let _both = (turns, swing);
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_hand_after_a_pair_with_a_pendulum_in_it_and_the_second(turns: u32) {
    let hands = two_hands();
    let swing = Pendulum { swings: turns };
    match turns {
        0 => fit(hands.0),
        1 => {
            let _both = (turns, swing);
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.1);
}

// the parts of one thing are all in their places before any of the places is
// dropped; but a thing inside it is put together first, and its places dropped

fn a_hand_in_a_pair_beside_a_part_and_the_first(turns: u32) {
    let hands = two_hands();
    let spare = part();
    match turns {
        0 => fit(hands.0),
        1 => fit((spare, hands.1)),
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_hand_in_a_pair_beside_a_part_and_the_second(turns: u32) {
    let hands = two_hands();
    let spare = part();
    match turns {
        0 => fit(hands.0),
        1 => fit((spare, hands.1)),
        _ => {}
    }
    oil(&hands);
    oil(&hands.1);
}

fn a_hand_in_a_pair_beside_a_pair_with_a_part_in_it_and_the_first(turns: u32) {
    let hands = two_hands();
    let spare = part();
    match turns {
        0 => fit(hands.0),
        1 => fit(((turns, spare), hands.1)),
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_hand_in_a_pair_beside_a_pair_with_a_part_in_it_and_the_second(turns: u32) {
    let hands = two_hands();
    let spare = part();
    match turns {
        0 => fit(hands.0),
        1 => fit(((turns, spare), hands.1)),
        _ => {}
    }
    oil(&hands);
    oil(&hands.1);
}

// where there is nothing to drop there is no such end: numbers, what is only
// borrowed, a struct of numbers though it is not Copy; and what a closure takes
// goes into it straight

fn a_hand_after_a_pair_of_numbers_and_the_first(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => fit(hands.0),
        1 => {
            let _both = (turns, turns);
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_hand_after_a_pair_of_numbers_and_the_second(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => fit(hands.0),
        1 => {
            let _both = (turns, turns);
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.1);
}

fn a_hand_after_a_number_that_may_be_there_and_the_first(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => fit(hands.0),
        1 => {
            let _found = Some(turns);
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_hand_after_a_number_that_may_be_there_and_the_second(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => fit(hands.0),
        1 => {
            let _found = Some(turns);
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.1);
}

fn a_hand_after_a_wheel_is_lost_and_the_first(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => fit(hands.0),
        1 => {
            let _wheel = Wheel::Lost;
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_hand_after_a_wheel_is_lost_and_the_second(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => fit(hands.0),
        1 => {
            let _wheel = Wheel::Lost;
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.1);
}

fn a_hand_after_a_key_is_cut_and_the_first(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => fit(hands.0),
        1 => {
            let _key = Key { teeth: turns };
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_hand_after_a_key_is_cut_and_the_second(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => fit(hands.0),
        1 => {
            let _key = Key { teeth: turns };
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.1);
}

fn a_hand_after_a_pair_with_a_key_in_it_and_the_first(turns: u32) {
    let hands = two_hands();
    let key = Key { teeth: 3 };
    match turns {
        0 => fit(hands.0),
        1 => {
            let _both = (turns, key);
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_hand_after_a_pair_with_a_key_in_it_and_the_second(turns: u32) {
    let hands = two_hands();
    let key = Key { teeth: 3 };
    match turns {
        0 => fit(hands.0),
        1 => {
            let _both = (turns, key);
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.1);
}

fn a_hand_after_a_pair_with_a_borrowed_part_in_it_and_the_first(turns: u32) {
    let hands = two_hands();
    let spare = part();
    match turns {
        0 => fit(hands.0),
        1 => {
            let _both = (turns, &spare);
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_hand_after_a_pair_with_a_borrowed_part_in_it_and_the_second(turns: u32) {
    let hands = two_hands();
    let spare = part();
    match turns {
        0 => fit(hands.0),
        1 => {
            let _both = (turns, &spare);
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.1);
}

fn a_hand_after_a_pair_with_a_counter_lent_to_it_and_the_first(turns: u32) {
    let hands = two_hands();
    let mut count = 0;
    let counter = &mut count;
    match turns {
        0 => fit(hands.0),
        1 => {
            let _both = (turns, counter);
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_hand_after_a_pair_with_a_counter_lent_to_it_and_the_second(turns: u32) {
    let hands = two_hands();
    let mut count = 0;
    let counter = &mut count;
    match turns {
        0 => fit(hands.0),
        1 => {
            let _both = (turns, counter);
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.1);
}

fn a_hand_after_a_bell_is_recast_and_the_first(turns: u32) {
    let hands = two_hands();
    let bell = Bell { note: part(), weight: 9 };
    match turns {
        0 => fit(hands.0),
        1 => {
            let _lighter = Bell { weight: turns, ..bell };
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_hand_after_a_bell_is_recast_and_the_second(turns: u32) {
    let hands = two_hands();
    let bell = Bell { note: part(), weight: 9 };
    match turns {
        0 => fit(hands.0),
        1 => {
            let _lighter = Bell { weight: turns, ..bell };
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.1);
}

fn a_hand_after_a_closure_takes_a_part_and_the_first(turns: u32) {
    let hands = two_hands();
    let spare = part();
    match turns {
        0 => fit(hands.0),
        1 => {
            let _later = move || spare.len();
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_hand_after_a_closure_takes_a_part_and_the_second(turns: u32) {
    let hands = two_hands();
    let spare = part();
    match turns {
        0 => fit(hands.0),
        1 => {
            let _later = move || spare.len();
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.1);
}

// a variable is dropped where its block ends, and what a statement leaves behind
// where the statement does

fn a_hand_after_a_part_is_kept_for_a_while_and_the_first(turns: u32) {
    let hands = two_hands();
    let spare = part();
    match turns {
        0 => fit(hands.0),
        1 => {
            {
                let _kept = spare;
            }
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_hand_after_a_part_is_kept_for_a_while_and_the_second(turns: u32) {
    let hands = two_hands();
    let spare = part();
    match turns {
        0 => fit(hands.0),
        1 => {
            {
                let _kept = spare;
            }
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.1);
}

fn a_hand_after_a_key_is_kept_for_a_while_and_the_first(turns: u32) {
    let hands = two_hands();
    let key = Key { teeth: 3 };
    match turns {
        0 => fit(hands.0),
        1 => {
            {
                let _kept = key;
            }
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_hand_after_a_key_is_kept_for_a_while_and_the_second(turns: u32) {
    let hands = two_hands();
    let key = Key { teeth: 3 };
    match turns {
        0 => fit(hands.0),
        1 => {
            {
                let _kept = key;
            }
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.1);
}

fn a_hand_after_a_part_is_left_lying_and_the_first(turns: u32) {
    let hands = two_hands();
    let spare = part();
    match turns {
        0 => fit(hands.0),
        1 => {
            spare;
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_hand_after_a_part_is_left_lying_and_the_second(turns: u32) {
    let hands = two_hands();
    let spare = part();
    match turns {
        0 => fit(hands.0),
        1 => {
            spare;
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.1);
}

fn a_hand_after_a_key_is_left_lying_and_the_first(turns: u32) {
    let hands = two_hands();
    let key = Key { teeth: 3 };
    match turns {
        0 => fit(hands.0),
        1 => {
            key;
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_hand_after_a_key_is_left_lying_and_the_second(turns: u32) {
    let hands = two_hands();
    let key = Key { teeth: 3 };
    match turns {
        0 => fit(hands.0),
        1 => {
            key;
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.1);
}

// and what a variable held is dropped when it is given something else

fn a_hand_after_another_part_is_picked_up_and_the_first(turns: u32) {
    let hands = two_hands();
    let spare = part();
    let mut held = part();
    match turns {
        0 => fit(hands.0),
        1 => {
            held = spare;
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_hand_after_another_part_is_picked_up_and_the_second(turns: u32) {
    let hands = two_hands();
    let spare = part();
    let mut held = part();
    match turns {
        0 => fit(hands.0),
        1 => {
            held = spare;
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.1);
}

fn a_hand_after_another_key_is_picked_up_and_the_first(turns: u32) {
    let hands = two_hands();
    let key = Key { teeth: 3 };
    let mut held = Key { teeth: 5 };
    match turns {
        0 => fit(hands.0),
        1 => {
            held = key;
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_hand_after_another_key_is_picked_up_and_the_second(turns: u32) {
    let hands = two_hands();
    let key = Key { teeth: 3 };
    let mut held = Key { teeth: 5 };
    match turns {
        0 => fit(hands.0),
        1 => {
            held = key;
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.1);
}

// the rest of what ends a stretch, one thing to a function: the second hand
// goes after it, in the second arm, and so the first hand is a mistake of its
// own to report

fn seats<T>(_part: T) -> bool {
    true
}

struct Tooth(u32);

enum Stroke {
    Hours(u32),
    Quarter,
}

fn after_a_part_is_measured(turns: u32) {
    let hands = two_hands();
    let spare = part();
    match turns {
        0 => fit(hands.0),
        1 => {
            let _long = spare.len();
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn after_a_line_is_written(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => fit(hands.0),
        1 => {
            let _line = format!("{} turns", turns);
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn after_a_row_is_filled(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => fit(hands.0),
        1 => {
            let _row = vec![turns; 2];
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn after_a_number_that_may_not_be_there(turns: u32) -> Option<u32> {
    let hands = two_hands();
    let maybe = Some(turns);
    match turns {
        0 => fit(hands.0),
        1 => {
            let _turns = maybe?;
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
    None
}

fn after_a_way_out_is_taken(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => fit(hands.0),
        1 => {
            'out: {
                break 'out;
            }
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn after_a_stroke_is_picked_out(turns: u32) {
    let hands = two_hands();
    let strokes = [turns, 2];
    match turns {
        0 => fit(hands.0),
        1 => {
            let _stroke = strokes[0];
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn after_a_shared_number_is_read(turns: u32) {
    let hands = two_hands();
    let shared = std::rc::Rc::new(turns);
    match turns {
        0 => fit(hands.0),
        1 => {
            let _held = *shared;
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn after_a_number_is_turned_back(turns: u32) {
    let hands = two_hands();
    let wound = 4;
    match turns {
        0 => fit(hands.0),
        1 => {
            let _back = -wound;
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn after_a_number_is_halved(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => fit(hands.0),
        1 => {
            let _half = turns / 2;
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn after_a_number_is_doubled_by_a_shift(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => fit(hands.0),
        1 => {
            let _twice = turns << 1;
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn after_two_parts_are_compared(turns: u32) {
    let hands = two_hands();
    let spare = part();
    let part_two = part();
    match turns {
        0 => fit(hands.0),
        1 => {
            let _same = spare == part_two;
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn after_two_things_are_asked(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => fit(hands.0),
        1 => {
            let _both = turns > 2 && turns < 9;
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn after_a_count_goes_up(turns: u32) {
    let hands = two_hands();
    let mut count = 0;
    match turns {
        0 => fit(hands.0),
        1 => {
            count += 1;
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn after_a_part_is_added_to(turns: u32) {
    let hands = two_hands();
    let mut held = part();
    match turns {
        0 => fit(hands.0),
        1 => {
            held += "s";
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn after_a_span_with_its_end(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => fit(hands.0),
        1 => {
            let _span = 1..=turns;
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

// what a place is dropped for hangs on its type, all the way down

fn after_a_pair_with_a_pair_in_it(turns: u32) {
    let hands = two_hands();
    let both = (turns, part());
    match turns {
        0 => fit(hands.0),
        1 => {
            let _more = (both, turns);
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn after_a_pair_with_a_bell_in_it(turns: u32) {
    let hands = two_hands();
    let bell = Bell { note: part(), weight: 9 };
    match turns {
        0 => fit(hands.0),
        1 => {
            let _more = (bell, turns);
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn after_a_pair_with_what_may_have_failed(turns: u32) {
    let hands = two_hands();
    let outcome: Result<u32, String> = Ok(turns);
    match turns {
        0 => fit(hands.0),
        1 => {
            let _more = (turns, outcome);
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn after_a_pair_with_what_may_have_worked(turns: u32) {
    let hands = two_hands();
    let outcome: Result<String, u32> = Err(turns);
    match turns {
        0 => fit(hands.0),
        1 => {
            let _more = (turns, outcome);
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn after_a_pair_with_a_row_in_it(turns: u32) {
    let hands = two_hands();
    let row = [part()];
    match turns {
        0 => fit(hands.0),
        1 => {
            let _more = (row, turns);
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

// where the hand goes inside what has ways of its own through it, it goes on one
// of those ways

fn in_a_loop(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => fit(hands.0),
        1 => loop {
            fit(hands.1);
            break;
        },
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn where_something_holds(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => fit(hands.0),
        1 => {
            if turns > 2 {
                fit(hands.1);
            }
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn on_the_right_of_an_and(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => fit(hands.0),
        1 => {
            let _ok = turns > 2 && seats(hands.1);
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn where_a_let_does_not_match(turns: u32) {
    let hands = two_hands();
    let maybe = Some(turns);
    'looking: {
        match turns {
            0 => fit(hands.0),
            1 => {
                let Some(_turns) = maybe else {
                    fit(hands.1);
                    break 'looking;
                };
            }
            _ => {}
        }
    }
    oil(&hands);
    oil(&hands.0);
}

// and what does not end one: the first hand is no mistake of its own then

fn after_a_boxed_number_is_read(turns: u32) {
    let hands = two_hands();
    let boxed = Box::new(turns);
    match turns {
        0 => fit(hands.0),
        1 => {
            let _held = *boxed;
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn after_a_rate_is_turned_back(turns: u32) {
    let hands = two_hands();
    let rate = 1.5;
    match turns {
        0 => fit(hands.0),
        1 => {
            let _back = -rate;
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn after_the_bits_of_a_number_are_turned(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => fit(hands.0),
        1 => {
            let _rest = !turns;
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn after_the_last_bit_is_asked_for(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => fit(hands.0),
        1 => {
            let _low = turns & 1;
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn after_a_rate_goes_up(turns: u32) {
    let hands = two_hands();
    let rate = 1.5;
    match turns {
        0 => fit(hands.0),
        1 => {
            let _more = rate + 0.5;
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn after_a_rate_is_doubled(turns: u32) {
    let hands = two_hands();
    let mut rate = 1.5;
    match turns {
        0 => fit(hands.0),
        1 => {
            rate *= 2.0;
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn after_a_bit_is_set(turns: u32) {
    let hands = two_hands();
    let mut count = 0;
    match turns {
        0 => fit(hands.0),
        1 => {
            count |= 1;
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn after_a_span_without_its_end(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => fit(hands.0),
        1 => {
            let _span = 1..turns;
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn after_a_number_that_fits(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => fit(hands.0),
        1 => {
            let _fits: Result<u32, String> = Ok(turns);
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn after_a_number_that_does_not(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => fit(hands.0),
        1 => {
            let _fits: Result<String, u32> = Err(turns);
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn after_a_tooth_is_cut(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => fit(hands.0),
        1 => {
            let _tooth = Tooth(turns);
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn after_the_hours_are_struck(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => fit(hands.0),
        1 => {
            let _stroke = Stroke::Hours(turns);
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn after_a_part_is_looked_past(turns: u32) {
    let hands = two_hands();
    let spare = part();
    match turns {
        0 => fit(hands.0),
        1 => {
            _ = spare;
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn after_a_pair_with_a_row_of_keys_in_it(turns: u32) {
    let hands = two_hands();
    let keys = [Key { teeth: 3 }];
    match turns {
        0 => fit(hands.0),
        1 => {
            let _more = (keys, turns);
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn after_a_pair_with_what_may_be_a_key(turns: u32) {
    let hands = two_hands();
    let found = Some(Key { teeth: 3 });
    match turns {
        0 => fit(hands.0),
        1 => {
            let _more = (turns, found);
            fit(hands.1)
        }
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

// a place is kept track of from where it is first come to, and that may be in a
// later arm than the one that is come to last

fn the_first_hand_after_a_call_in_one_arm_and_at_once_in_another_and_the_first(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => {
            wind();
            fit(hands.0)
        }
        1 => fit(hands.1),
        2 => fit(hands.0),
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn the_first_hand_after_a_call_in_one_arm_and_at_once_in_another_and_the_second(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => {
            wind();
            fit(hands.0)
        }
        1 => fit(hands.1),
        2 => fit(hands.0),
        _ => {}
    }
    oil(&hands);
    oil(&hands.1);
}

// what comes after a `match` is come to after all of it

fn a_hand_in_an_arm_and_the_other_after_the_match(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => fit(hands.0),
        _ => {}
    }
    fit(hands.1);
    oil(&hands);
    oil(&hands.0);
}

// an arm that can match in more ways than one is come to after the ways are

fn a_hand_in_an_arm_and_the_other_in_an_arm_for_two_wheels() {
    let hands = two_hands();
    let wheel = a_wheel();
    match wheel {
        Wheel::Steel(_, _) => fit(hands.0),
        Wheel::Brass(_) | Wheel::Wood(_) => fit(hands.1),
        Wheel::Lost => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_hand_in_an_arm_and_the_other_in_an_arm_that_names_either_of_two_wheels() {
    let hands = two_hands();
    let wheel = a_wheel();
    match wheel {
        Wheel::Steel(_, _) => fit(hands.0),
        Wheel::Brass(_name) | Wheel::Wood(_name) => fit(hands.1),
        Wheel::Lost => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_part_by_either_of_two_patterns_and_another_where_one_matched(turns: u32) {
    let four = (part(), part(), part(), turns);
    if let (_kept, _, _, 0) | (_, _kept, _, _) = four {
        fit(four.2);
    }
    oil(&four);
    oil(&four.0);
}

// what a closure gives away is taken in the order the struct has it, too, and
// the hands of a pair in theirs

fn chime_and_spring_given_away_by_a_closure_and_the_spring() {
    let clock = a_clock();
    let strike = move || {
        fit(clock.chime);
        fit(clock.spring);
    };
    oil(&clock);
    oil(&clock.spring);
    strike();
}

fn chime_and_spring_given_away_by_a_closure_and_the_chime() {
    let clock = a_clock();
    let strike = move || {
        fit(clock.chime);
        fit(clock.spring);
    };
    oil(&clock);
    oil(&clock.chime);
    strike();
}

fn the_second_hand_and_the_first_taken_by_a_closure_and_the_first() {
    let hands = two_hands();
    let swap = move || {
        oil(&hands.1);
        oil(&hands.0);
    };
    oil(&hands);
    oil(&hands.0);
    swap();
}

fn the_second_hand_and_the_first_taken_by_a_closure_and_the_second() {
    let hands = two_hands();
    let swap = move || {
        oil(&hands.1);
        oil(&hands.0);
    };
    oil(&hands);
    oil(&hands.1);
    swap();
}

// an arm that asks takes what it binds once it has its answer: later than what
// the arms that do not ask take, wherever the `match` is

fn a_hand_by_each_arm_and_the_first_asks_and_the_first(wound: bool) {
    let hands = two_hands();
    match hands {
        (long, _) if wound => fit(long),
        (_, short) => fit(short),
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_hand_by_each_arm_and_the_first_asks_and_the_second(wound: bool) {
    let hands = two_hands();
    match hands {
        (long, _) if wound => fit(long),
        (_, short) => fit(short),
    }
    oil(&hands);
    oil(&hands.1);
}

fn a_hand_by_each_arm_and_the_first_asks_for_the_second_hand_and_the_first(wound: bool) {
    let hands = two_hands();
    match hands {
        (_, short) if wound => fit(short),
        (long, _) => fit(long),
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_hand_by_each_arm_and_the_first_asks_for_the_second_hand_and_the_second(wound: bool) {
    let hands = two_hands();
    match hands {
        (_, short) if wound => fit(short),
        (long, _) => fit(long),
    }
    oil(&hands);
    oil(&hands.1);
}

fn a_hand_by_each_of_two_arms_that_ask_and_the_first(wound: bool) {
    let hands = two_hands();
    match hands {
        (long, _) if wound => fit(long),
        (_, short) if !wound => fit(short),
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_hand_by_each_of_two_arms_that_ask_and_the_second(wound: bool) {
    let hands = two_hands();
    match hands {
        (long, _) if wound => fit(long),
        (_, short) if !wound => fit(short),
        _ => {}
    }
    oil(&hands);
    oil(&hands.1);
}

fn a_hand_by_an_arm_that_asks_inside_the_last_arm_and_the_first(turns: u32, wound: bool) {
    let hands = two_hands();
    match turns {
        0 => fit(hands.1),
        _ => match hands {
            (long, _) if wound => fit(long),
            _ => {}
        },
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_hand_by_an_arm_that_asks_inside_the_last_arm_and_the_second(turns: u32, wound: bool) {
    let hands = two_hands();
    match turns {
        0 => fit(hands.1),
        _ => match hands {
            (long, _) if wound => fit(long),
            _ => {}
        },
    }
    oil(&hands);
    oil(&hands.1);
}

fn the_second_hand_by_an_arm_that_asks_inside_the_last_arm_and_the_first(turns: u32, wound: bool) {
    let hands = two_hands();
    match turns {
        0 => fit(hands.0),
        _ => match hands {
            (_, short) if wound => fit(short),
            _ => {}
        },
    }
    oil(&hands);
    oil(&hands.0);
}

fn the_second_hand_by_an_arm_that_asks_inside_the_last_arm_and_the_second(turns: u32, wound: bool) {
    let hands = two_hands();
    match turns {
        0 => fit(hands.0),
        _ => match hands {
            (_, short) if wound => fit(short),
            _ => {}
        },
    }
    oil(&hands);
    oil(&hands.1);
}

fn a_hand_by_an_arm_that_asks_inside_the_first_arm_and_the_first(turns: u32, wound: bool) {
    let hands = two_hands();
    match turns {
        0 => match hands {
            (long, _) if wound => fit(long),
            _ => {}
        },
        _ => fit(hands.1),
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_hand_by_an_arm_that_asks_inside_the_first_arm_and_the_second(turns: u32, wound: bool) {
    let hands = two_hands();
    match turns {
        0 => match hands {
            (long, _) if wound => fit(long),
            _ => {}
        },
        _ => fit(hands.1),
    }
    oil(&hands);
    oil(&hands.1);
}

fn the_second_hand_by_an_arm_that_asks_inside_the_first_arm_and_the_first(turns: u32, wound: bool) {
    let hands = two_hands();
    match turns {
        0 => match hands {
            (_, short) if wound => fit(short),
            _ => {}
        },
        _ => fit(hands.0),
    }
    oil(&hands);
    oil(&hands.0);
}

fn the_second_hand_by_an_arm_that_asks_inside_the_first_arm_and_the_second(turns: u32, wound: bool) {
    let hands = two_hands();
    match turns {
        0 => match hands {
            (_, short) if wound => fit(short),
            _ => {}
        },
        _ => fit(hands.0),
    }
    oil(&hands);
    oil(&hands.1);
}

// what the asking itself gives away goes when the asking is come to

fn a_hand_in_the_asking_and_the_other_by_the_arm_and_the_first(turns: u32) {
    let hands = two_hands();
    match turns {
        n if {
            fit(hands.0);
            n > 1
        } => fit(hands.1),
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_hand_in_the_asking_and_the_other_by_the_arm_and_the_second(turns: u32) {
    let hands = two_hands();
    match turns {
        n if {
            fit(hands.0);
            n > 1
        } => fit(hands.1),
        _ => {}
    }
    oil(&hands);
    oil(&hands.1);
}

fn the_second_hand_in_the_asking_and_the_other_by_the_arm_and_the_first(turns: u32) {
    let hands = two_hands();
    match turns {
        n if {
            fit(hands.1);
            n > 1
        } => fit(hands.0),
        _ => {}
    }
    oil(&hands);
    oil(&hands.0);
}

fn the_second_hand_in_the_asking_and_the_other_by_the_arm_and_the_second(turns: u32) {
    let hands = two_hands();
    match turns {
        n if {
            fit(hands.1);
            n > 1
        } => fit(hands.0),
        _ => {}
    }
    oil(&hands);
    oil(&hands.1);
}

fn a_hand_in_an_asking_inside_the_last_arm_and_the_first(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => fit(hands.1),
        _ => match turns {
            n if {
                fit(hands.0);
                n > 1
            } => {}
            _ => {}
        },
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_hand_in_an_asking_inside_the_last_arm_and_the_second(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => fit(hands.1),
        _ => match turns {
            n if {
                fit(hands.0);
                n > 1
            } => {}
            _ => {}
        },
    }
    oil(&hands);
    oil(&hands.1);
}

fn the_second_hand_in_an_asking_inside_the_last_arm_and_the_first(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => fit(hands.0),
        _ => match turns {
            n if {
                fit(hands.1);
                n > 1
            } => {}
            _ => {}
        },
    }
    oil(&hands);
    oil(&hands.0);
}

fn the_second_hand_in_an_asking_inside_the_last_arm_and_the_second(turns: u32) {
    let hands = two_hands();
    match turns {
        0 => fit(hands.0),
        _ => match turns {
            n if {
                fit(hands.1);
                n > 1
            } => {}
            _ => {}
        },
    }
    oil(&hands);
    oil(&hands.1);
}

fn a_hand_by_a_matches_that_asks_inside_the_last_arm_and_the_first(turns: u32, wound: bool) {
    let hands = two_hands();
    match turns {
        0 => fit(hands.1),
        _ => {
            matches!(hands, (_long, _) if wound);
        }
    }
    oil(&hands);
    oil(&hands.0);
}

fn a_hand_by_a_matches_that_asks_inside_the_last_arm_and_the_second(turns: u32, wound: bool) {
    let hands = two_hands();
    match turns {
        0 => fit(hands.1),
        _ => {
            matches!(hands, (_long, _) if wound);
        }
    }
    oil(&hands);
    oil(&hands.1);
}

fn the_second_hand_by_a_matches_that_asks_inside_the_last_arm_and_the_first(turns: u32, wound: bool) {
    let hands = two_hands();
    match turns {
        0 => fit(hands.0),
        _ => {
            matches!(hands, (_, _short) if wound);
        }
    }
    oil(&hands);
    oil(&hands.0);
}

fn the_second_hand_by_a_matches_that_asks_inside_the_last_arm_and_the_second(turns: u32, wound: bool) {
    let hands = two_hands();
    match turns {
        0 => fit(hands.0),
        _ => {
            matches!(hands, (_, _short) if wound);
        }
    }
    oil(&hands);
    oil(&hands.1);
}

fn main() {
    both_hands_then_the_pair_and_the_first();
    both_hands_then_the_pair_and_the_second();
    the_second_hand_first_then_the_pair_and_each();
    both_hands_then_the_first_and_the_pair();
    both_hands_then_the_second_and_the_pair();
    both_hands_then_the_pair_given_away_and_a_hand();
    a_hand_then_the_pair_given_away_and_the_hand();
    a_hand_on_each_way_and_the_first(true);
    a_hand_on_each_way_and_the_second(true);
    the_second_hand_on_the_first_way_and_the_first(true);
    the_second_hand_on_the_first_way_and_the_second(true);
    a_hand_in_each_arm_and_the_first(0);
    a_hand_in_each_arm_and_the_second(0);
    a_hand_kept_in_each_arm_and_the_first(0);
    a_hand_kept_in_each_arm_and_the_second(0);
    a_hand_in_each_arm_after_a_comparison_and_the_first(0);
    a_hand_in_each_arm_after_a_comparison_and_the_second(0);
    a_hand_in_each_arm_after_a_call_and_the_first(0);
    a_hand_in_each_arm_after_a_call_and_the_second(0);
    a_hand_in_each_arm_after_a_sum_and_the_first(0);
    a_hand_in_each_arm_after_a_sum_and_the_second(0);
    a_hand_in_each_arm_and_the_second_arm_calls_first_and_the_first(0);
    a_hand_in_each_arm_and_the_second_arm_calls_first_and_the_second(0);
    a_hand_in_each_arm_and_the_first_arm_calls_first_and_the_first(0);
    a_hand_in_each_arm_and_the_first_arm_calls_first_and_the_second(0);
    a_name_in_each_arm_and_brass_again();
    a_name_in_each_arm_and_steel_again();
    a_name_in_each_arm_and_wood_again();
    a_name_in_one_arm_for_all_and_brass_again();
    a_name_in_one_arm_for_all_and_steel_again();
    a_name_in_one_arm_for_all_and_wood_again();
    a_name_in_each_arm_and_the_first_asks_and_brass_again(true);
    a_name_in_each_arm_and_the_first_asks_and_steel_again(true);
    a_name_in_each_arm_and_the_first_asks_and_wood_again(true);
    a_name_in_each_arm_and_the_last_asks_and_brass_again(true);
    a_name_in_each_arm_and_the_last_asks_and_steel_again(true);
    a_name_in_each_arm_and_the_last_asks_and_wood_again(true);
    a_name_if_it_is_either_of_two_and_brass_again();
    a_name_if_it_is_either_of_two_and_steel_again();
    both_hands_by_a_pattern_and_the_first();
    both_hands_by_a_pattern_and_the_second();
    spring_and_chime_by_a_pattern_and_the_spring();
    spring_and_chime_by_a_pattern_and_the_chime();
    chime_and_spring_by_a_pattern_and_the_spring();
    chime_and_spring_by_a_pattern_and_the_chime();
    chime_and_spring_in_one_go_and_the_spring();
    chime_and_spring_in_one_go_and_the_chime();
    chime_and_spring_taken_by_a_closure_and_the_spring();
    chime_and_spring_taken_by_a_closure_and_the_chime();
    both_hands_then_the_spring_and_the_spring();
    both_hands_then_the_spring_and_the_hands();
    both_hands_then_the_spring_and_a_hand();
    the_spring_then_both_hands_and_the_spring();
    the_spring_then_both_hands_and_the_hands();
    the_spring_then_both_hands_and_a_hand();
    the_second_hand_set_and_then_both_gone_and_the_first();
    the_second_hand_set_and_then_both_gone_and_the_second();
    the_first_hand_gone_and_put_back_and_then_both_gone_and_the_first();
    the_first_hand_gone_and_put_back_and_then_both_gone_and_the_second();
    all_or_one_hand_and_then_each_hand(true);
    one_hand_or_all_and_then_each_hand(true);
    all_or_one_hand_and_then_the_pair_and_the_hand(true);
    a_hand_where_there_are_no_turns_and_the_first(None, true);
    a_hand_where_there_are_no_turns_and_the_second(None, true);
    the_spring_put_back_and_looked_at();
    the_spring_put_back_and_the_chime_looked_at();
    the_spring_put_back_and_given_away_and_looked_at();
    a_hand_put_back_and_the_clock_looked_at();
    a_hand_put_back_and_each_hand_looked_at();
    the_spring_put_back_on_one_way_and_looked_at(true);
    a_hand_after_a_pair_with_a_part_in_it_and_the_first(1);
    a_hand_after_a_pair_with_a_part_in_it_and_the_second(1);
    a_hand_after_a_row_of_parts_and_the_first(1);
    a_hand_after_a_row_of_parts_and_the_second(1);
    a_hand_after_a_part_that_may_be_there_and_the_first(1);
    a_hand_after_a_part_that_may_be_there_and_the_second(1);
    a_hand_after_a_wheel_is_named_and_the_first(1);
    a_hand_after_a_wheel_is_named_and_the_second(1);
    a_hand_after_a_bell_is_cast_and_the_first(1);
    a_hand_after_a_bell_is_cast_and_the_second(1);
    a_hand_after_a_pair_with_a_box_in_it_and_the_first(1);
    a_hand_after_a_pair_with_a_box_in_it_and_the_second(1);
    a_hand_after_a_pair_with_what_may_be_a_part_and_the_first(1);
    a_hand_after_a_pair_with_what_may_be_a_part_and_the_second(1);
    a_hand_after_a_pair_with_a_pendulum_in_it_and_the_first(1);
    a_hand_after_a_pair_with_a_pendulum_in_it_and_the_second(1);
    a_hand_in_a_pair_beside_a_part_and_the_first(1);
    a_hand_in_a_pair_beside_a_part_and_the_second(1);
    a_hand_in_a_pair_beside_a_pair_with_a_part_in_it_and_the_first(1);
    a_hand_in_a_pair_beside_a_pair_with_a_part_in_it_and_the_second(1);
    a_hand_after_a_pair_of_numbers_and_the_first(1);
    a_hand_after_a_pair_of_numbers_and_the_second(1);
    a_hand_after_a_number_that_may_be_there_and_the_first(1);
    a_hand_after_a_number_that_may_be_there_and_the_second(1);
    a_hand_after_a_wheel_is_lost_and_the_first(1);
    a_hand_after_a_wheel_is_lost_and_the_second(1);
    a_hand_after_a_key_is_cut_and_the_first(1);
    a_hand_after_a_key_is_cut_and_the_second(1);
    a_hand_after_a_pair_with_a_key_in_it_and_the_first(1);
    a_hand_after_a_pair_with_a_key_in_it_and_the_second(1);
    a_hand_after_a_pair_with_a_borrowed_part_in_it_and_the_first(1);
    a_hand_after_a_pair_with_a_borrowed_part_in_it_and_the_second(1);
    a_hand_after_a_pair_with_a_counter_lent_to_it_and_the_first(1);
    a_hand_after_a_pair_with_a_counter_lent_to_it_and_the_second(1);
    a_hand_after_a_bell_is_recast_and_the_first(1);
    a_hand_after_a_bell_is_recast_and_the_second(1);
    a_hand_after_a_closure_takes_a_part_and_the_first(1);
    a_hand_after_a_closure_takes_a_part_and_the_second(1);
    a_hand_after_a_part_is_kept_for_a_while_and_the_first(1);
    a_hand_after_a_part_is_kept_for_a_while_and_the_second(1);
    a_hand_after_a_key_is_kept_for_a_while_and_the_first(1);
    a_hand_after_a_key_is_kept_for_a_while_and_the_second(1);
    a_hand_after_a_part_is_left_lying_and_the_first(1);
    a_hand_after_a_part_is_left_lying_and_the_second(1);
    a_hand_after_a_key_is_left_lying_and_the_first(1);
    a_hand_after_a_key_is_left_lying_and_the_second(1);
    a_hand_after_another_part_is_picked_up_and_the_first(1);
    a_hand_after_another_part_is_picked_up_and_the_second(1);
    a_hand_after_another_key_is_picked_up_and_the_first(1);
    a_hand_after_another_key_is_picked_up_and_the_second(1);
    after_a_part_is_measured(1);
    after_a_line_is_written(1);
    after_a_row_is_filled(1);
    after_a_number_that_may_not_be_there(1);
    after_a_way_out_is_taken(1);
    after_a_stroke_is_picked_out(1);
    after_a_shared_number_is_read(1);
    after_a_number_is_turned_back(1);
    after_a_number_is_halved(1);
    after_a_number_is_doubled_by_a_shift(1);
    after_two_parts_are_compared(1);
    after_two_things_are_asked(1);
    after_a_count_goes_up(1);
    after_a_part_is_added_to(1);
    after_a_span_with_its_end(1);
    after_a_pair_with_a_pair_in_it(1);
    after_a_pair_with_a_bell_in_it(1);
    after_a_pair_with_what_may_have_failed(1);
    after_a_pair_with_what_may_have_worked(1);
    after_a_pair_with_a_row_in_it(1);
    in_a_loop(1);
    where_something_holds(1);
    on_the_right_of_an_and(1);
    where_a_let_does_not_match(1);
    after_a_boxed_number_is_read(1);
    after_a_rate_is_turned_back(1);
    after_the_bits_of_a_number_are_turned(1);
    after_the_last_bit_is_asked_for(1);
    after_a_rate_goes_up(1);
    after_a_rate_is_doubled(1);
    after_a_bit_is_set(1);
    after_a_span_without_its_end(1);
    after_a_number_that_fits(1);
    after_a_number_that_does_not(1);
    after_a_tooth_is_cut(1);
    after_the_hours_are_struck(1);
    after_a_part_is_looked_past(1);
    after_a_pair_with_a_row_of_keys_in_it(1);
    after_a_pair_with_what_may_be_a_key(1);
    the_first_hand_after_a_call_in_one_arm_and_at_once_in_another_and_the_first(0);
    the_first_hand_after_a_call_in_one_arm_and_at_once_in_another_and_the_second(0);
    a_hand_in_an_arm_and_the_other_after_the_match(0);
    a_hand_in_an_arm_and_the_other_in_an_arm_for_two_wheels();
    a_hand_in_an_arm_and_the_other_in_an_arm_that_names_either_of_two_wheels();
    a_part_by_either_of_two_patterns_and_another_where_one_matched(0);
    chime_and_spring_given_away_by_a_closure_and_the_spring();
    chime_and_spring_given_away_by_a_closure_and_the_chime();
    the_second_hand_and_the_first_taken_by_a_closure_and_the_first();
    the_second_hand_and_the_first_taken_by_a_closure_and_the_second();
    a_hand_by_each_arm_and_the_first_asks_and_the_first(true);
    a_hand_by_each_arm_and_the_first_asks_and_the_second(true);
    a_hand_by_each_arm_and_the_first_asks_for_the_second_hand_and_the_first(true);
    a_hand_by_each_arm_and_the_first_asks_for_the_second_hand_and_the_second(true);
    a_hand_by_each_of_two_arms_that_ask_and_the_first(true);
    a_hand_by_each_of_two_arms_that_ask_and_the_second(true);
    a_hand_by_an_arm_that_asks_inside_the_last_arm_and_the_first(0, true);
    a_hand_by_an_arm_that_asks_inside_the_last_arm_and_the_second(0, true);
    the_second_hand_by_an_arm_that_asks_inside_the_last_arm_and_the_first(0, true);
    the_second_hand_by_an_arm_that_asks_inside_the_last_arm_and_the_second(0, true);
    a_hand_by_an_arm_that_asks_inside_the_first_arm_and_the_first(0, true);
    a_hand_by_an_arm_that_asks_inside_the_first_arm_and_the_second(0, true);
    the_second_hand_by_an_arm_that_asks_inside_the_first_arm_and_the_first(0, true);
    the_second_hand_by_an_arm_that_asks_inside_the_first_arm_and_the_second(0, true);
    a_hand_in_the_asking_and_the_other_by_the_arm_and_the_first(0);
    a_hand_in_the_asking_and_the_other_by_the_arm_and_the_second(0);
    the_second_hand_in_the_asking_and_the_other_by_the_arm_and_the_first(0);
    the_second_hand_in_the_asking_and_the_other_by_the_arm_and_the_second(0);
    a_hand_in_an_asking_inside_the_last_arm_and_the_first(0);
    a_hand_in_an_asking_inside_the_last_arm_and_the_second(0);
    the_second_hand_in_an_asking_inside_the_last_arm_and_the_first(0);
    the_second_hand_in_an_asking_inside_the_last_arm_and_the_second(0);
    a_hand_by_a_matches_that_asks_inside_the_last_arm_and_the_first(0, true);
    a_hand_by_a_matches_that_asks_inside_the_last_arm_and_the_second(0, true);
    the_second_hand_by_a_matches_that_asks_inside_the_last_arm_and_the_first(0, true);
    the_second_hand_by_a_matches_that_asks_inside_the_last_arm_and_the_second(0, true);
}
