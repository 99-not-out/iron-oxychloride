// A value that is gone on only some of the ways through the code is still
// gone, as far as the code after them can tell. Every function here is
// refused for that; rustc's errors are in moved_on_some_path.expected.

fn post(letter: String) -> usize {
    letter.len()
}

fn weigh(parcel: &Vec<u32>) -> u32 {
    parcel.iter().sum()
}

fn ship(parcel: Vec<u32>) -> bool {
    parcel.len() > 2
}

fn one_branch(urgent: bool) {
    let letter = String::from("to the harbour master");
    if urgent {
        post(letter);
    }
    println!("{}", letter);
}

fn the_other_branch(urgent: bool) {
    let letter = String::from("to the lighthouse");
    if urgent {
        println!("held back");
    } else {
        post(letter);
    }
    println!("{}", letter.len());
}

fn one_arm(route: Option<u32>) {
    let parcel = vec![4, 5, 6];
    match route {
        Some(0) => println!("nowhere to send it"),
        Some(_) => {
            ship(parcel);
        }
        None => println!("no route"),
    }
    println!("{}", weigh(&parcel));
}

fn every_turn() {
    let letter = String::from("a circular");
    for round in 0..3 {
        println!("{} {}", round, post(letter));
    }
}

fn a_later_turn(mut stops: u32) {
    let parcel = vec![1, 2, 3];
    while stops > 0 {
        if stops == 1 {
            ship(parcel);
        }
        stops -= 1;
    }
}

fn before_the_break() -> u32 {
    let parcel = vec![7, 8];
    let mut tries = 0;
    loop {
        tries += 1;
        if tries > 2 {
            ship(parcel);
            break;
        }
    }
    weigh(&parcel) + tries
}

fn round_again(queue: Vec<u32>) {
    let label = String::from("fragile");
    for item in queue {
        if item % 2 == 0 {
            continue;
        }
        post(label);
    }
}

fn if_it_gets_that_far(ready: bool) {
    let parcel = vec![9];
    if ready && ship(parcel) {
        println!("gone");
    }
    println!("{}", weigh(&parcel));
}

fn out_of_a_block(early: bool) -> usize {
    let letter = String::from("by hand");
    let posted = 'desk: {
        if early {
            break 'desk post(letter);
        }
        0
    };
    posted + letter.len()
}

fn mended_on_one_side(again: bool) {
    let mut letter = String::from("first draft");
    post(letter);
    if again {
        letter = String::from("second draft");
    }
    println!("{}", letter);
}

fn while_there_is_one(mut pile: Vec<u32>) {
    let parcel = vec![1];
    while let Some(top) = pile.pop() {
        println!("{} {}", top, ship(parcel));
    }
}

fn before_going_round_again(queue: Vec<u32>) {
    let letter = String::from("to the customs house");
    for stop in queue {
        if stop == 0 {
            post(letter);
            continue;
        }
        println!("stop {}", stop);
    }
}

fn after_a_loop_that_was_left(urgent: bool) {
    let letter = String::from("to the pilot");
    post(letter);
    loop {
        if urgent {
            break;
        }
    }
    if urgent {
        println!("{}", letter);
    } else {
        println!("{}", letter.len());
    }
}

fn sent_or_never_written(urgent: bool) {
    let letter: String;
    if urgent {
        letter = String::from("to the ferryman");
        post(letter);
    }
    post(letter);
}

fn in_an_arm_with_a_condition_and_in_the_next(route: Option<u32>, urgent: bool) {
    let parcel = vec![1, 2];
    ship(parcel);
    match route {
        Some(n) if urgent => {
            println!("{} {}", n, weigh(&parcel));
        }
        Some(n) => {
            println!("{} {}", n, parcel.len());
        }
        None => {}
    }
}

fn in_the_condition_of_an_arm_and_in_the_next(route: Option<u32>) {
    let parcel = vec![1, 2];
    ship(parcel);
    match route {
        Some(n) if parcel.len() > 1 => println!("{}", n),
        Some(n) => println!("{} {}", n, weigh(&parcel)),
        None => {}
    }
}

fn if_both_or_if_not(urgent: bool, paid: bool) {
    let letter = String::from("to the chandler");
    post(letter);
    if urgent && paid {
        println!("{}", letter);
    } else {
        println!("{}", letter.len());
    }
}

fn if_either_or_if_neither(urgent: bool, paid: bool) {
    let letter = String::from("to the sailmaker");
    post(letter);
    if urgent || paid {
        println!("{}", letter);
    } else {
        println!("{}", letter.len());
    }
}

fn asked_on_the_right_of_an_and(urgent: bool) {
    let letter = String::from("to the cooper");
    post(letter);
    if urgent && letter.is_empty() {
        println!("{}", letter);
    } else {
        println!("{}", letter.len());
    }
}

fn asked_on_the_right_of_an_or(urgent: bool) {
    let letter = String::from("to the rigger");
    post(letter);
    if urgent || letter.is_empty() {
        println!("{}", letter);
    } else {
        println!("{}", letter.len());
    }
}

fn while_both(urgent: bool, paid: bool) {
    let letter = String::from("to the tide office");
    post(letter);
    while urgent && paid {
        println!("{}", letter);
    }
    println!("{}", letter.len());
}

fn while_either(urgent: bool, paid: bool) {
    let letter = String::from("to the dry dock");
    post(letter);
    while urgent || paid {
        println!("{}", letter);
    }
    println!("{}", letter.len());
}

// The right of an `&&` or an `||` is not always come to: but where it is, and
// it gives something away, that is gone on every way on from there.

fn sent_on_the_right_of_an_and_and_wanted_where_both_held(ready: bool) {
    let parcel = vec![1, 2, 3];
    if ready && ship(parcel) {
        println!("{}", weigh(&parcel));
    }
}

fn sent_on_the_right_of_an_and_and_wanted_where_they_did_not(ready: bool) {
    let parcel = vec![4, 5];
    if ready && ship(parcel) {
        println!("gone");
    } else {
        println!("{}", weigh(&parcel));
    }
}

fn sent_on_the_right_of_an_or_and_wanted_where_one_held(ready: bool) {
    let parcel = vec![6];
    if ready || ship(parcel) {
        println!("{}", weigh(&parcel));
    }
}

fn sent_on_the_right_of_an_or_and_wanted_where_neither_held(ready: bool) {
    let parcel = vec![7, 8, 9];
    if ready || ship(parcel) {
        println!("gone, or never sent");
    } else {
        println!("{}", weigh(&parcel));
    }
}

fn sent_on_the_left_and_made_up_again_on_the_right(ready: bool) {
    let mut parcel = vec![7];
    if ship(parcel) && {
        parcel = vec![8];
        ready
    } {
        println!("made up again");
    }
    println!("{}", weigh(&parcel));
}

fn sent_in_the_asking_of_a_while(ready: bool) {
    let parcel = vec![2];
    while ready && ship(parcel) {
        break;
    }
    println!("{}", weigh(&parcel));
}

fn main() {
    one_branch(true);
    the_other_branch(false);
    one_arm(Some(2));
    every_turn();
    a_later_turn(3);
    println!("{}", before_the_break());
    round_again(vec![1, 2, 3]);
    if_it_gets_that_far(true);
    println!("{}", out_of_a_block(false));
    mended_on_one_side(false);
    while_there_is_one(vec![5, 6]);
    before_going_round_again(vec![1, 0]);
    after_a_loop_that_was_left(true);
    sent_or_never_written(true);
    in_an_arm_with_a_condition_and_in_the_next(Some(1), true);
    in_the_condition_of_an_arm_and_in_the_next(Some(1));
    if_both_or_if_not(true, false);
    if_either_or_if_neither(true, false);
    asked_on_the_right_of_an_and(true);
    asked_on_the_right_of_an_or(false);
    while_both(false, false);
    while_either(false, false);
    sent_on_the_right_of_an_and_and_wanted_where_both_held(true);
    sent_on_the_right_of_an_and_and_wanted_where_they_did_not(true);
    sent_on_the_right_of_an_or_and_wanted_where_one_held(false);
    sent_on_the_right_of_an_or_and_wanted_where_neither_held(false);
    sent_on_the_left_and_made_up_again_on_the_right(true);
    sent_in_the_asking_of_a_while(true);
}
