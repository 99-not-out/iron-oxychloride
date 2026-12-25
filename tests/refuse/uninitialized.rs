// `let x;` makes a variable with nothing in it, and it may not be read until
// every way to the reading has put something there. Every function here is
// refused for reading one too soon; rustc's errors are in
// uninitialized.expected.

fn spend(coins: Vec<u32>) -> usize {
    coins.len()
}

fn never_given() {
    let count: u32;
    println!("{}", count);
}

fn given_on_one_side(open: bool) {
    let sign;
    if open {
        sign = String::from("come in");
    }
    println!("{}", sign);
}

fn passed_on() -> usize {
    let purse: Vec<u32>;
    spend(purse)
}

fn lent() -> usize {
    let note: String;
    let reader = &note;
    reader.len()
}

fn added_to() {
    let mut total: u32;
    for coin in [1, 2, 5] {
        total += coin;
    }
}

fn given_in_some_arms(coins: u32) {
    let word;
    match coins {
        0 => word = "none",
        1 => {}
        _ => word = "some",
    }
    println!("{}", word);
}

fn a_part_before_the_whole() {
    let mut pair: (u32, u32);
    pair.0 = 3;
}

fn asked_something() -> usize {
    let name: String;
    name.len()
}

fn given_only_if_it_turns(mut turns: u32) -> u32 {
    let mut last;
    while turns > 0 {
        last = turns;
        turns -= 1;
    }
    last
}

fn handed_back() -> String {
    let answer: String;
    answer
}

fn left_to_a_closure() -> u32 {
    let base: u32;
    let add = |n: u32| n + base;
    add(1)
}

fn given_then_taken_then_read(again: bool) {
    let till;
    till = vec![1, 2];
    spend(till);
    if again {
        println!("{:?}", till);
    }
}

fn given_and_taken_on_one_way_only(again: bool) {
    let till;
    if again {
    } else {
        till = vec![3];
        spend(till);
    }
    println!("{:?}", till);
}

fn given_only_if_the_door_is_open(open: bool) {
    let count: u32;
    let ready = open && {
        count = 3;
        true
    };
    println!("{} {}", ready, count);
}

fn given_only_if_the_door_is_shut(open: bool) {
    let count: u32;
    let ready = open || {
        count = 3;
        true
    };
    println!("{} {}", ready, count);
}

// Asked as a condition, each side of an `&&` or an `||` leads somewhere of
// its own: and a side that gives the value is not on every way to where it
// is read.

fn given_on_the_right_and_read_where_they_did_not_both_hold(open: bool) {
    let count: u32;
    if open && {
        count = 3;
        false
    } {
        println!("never");
    } else {
        println!("{}", count);
    }
}

fn given_on_the_right_and_read_where_either_held(open: bool) {
    let count: u32;
    if open || {
        count = 3;
        true
    } {
        println!("{}", count);
    }
}

fn given_in_the_asking_of_a_while_and_read_after_it(open: bool) {
    let mut count: u32;
    let mut turns = 0;
    while turns < 2 && {
        count = 3;
        open
    } {
        turns += 1;
    }
    println!("{} {}", turns, count);
}

fn written_through_before_it_points_anywhere() {
    let slot: &mut u32;
    *slot = 4;
}

const FARE: u32 = 3;

fn compared_with_the_fare() {
    let coins: u32;
    match coins {
        FARE => println!("exact"),
        _ => println!("not exact"),
    }
}

fn main() {
    never_given();
    given_on_one_side(true);
    println!("{} {}", passed_on(), lent());
    added_to();
    given_in_some_arms(2);
    a_part_before_the_whole();
    println!("{} {}", asked_something(), given_only_if_it_turns(2));
    println!("{} {}", handed_back(), left_to_a_closure());
    given_then_taken_then_read(false);
    given_and_taken_on_one_way_only(false);
    given_only_if_the_door_is_open(true);
    given_only_if_the_door_is_shut(false);
    given_on_the_right_and_read_where_they_did_not_both_hold(true);
    given_on_the_right_and_read_where_either_held(false);
    given_in_the_asking_of_a_while_and_read_after_it(true);
    written_through_before_it_points_anywhere();
    compared_with_the_fare();
}
