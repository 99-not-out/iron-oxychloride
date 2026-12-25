// A thing is written to, read or given away while it is lent. Each function
// is a case of its own; those that Rust allows say so.

fn swallow(text: String) -> usize {
    text.len()
}

fn refilled_while_watched() {
    let mut jar = 3u32;
    let level = &jar;
    jar = 10;
    println!("{}", level);
}

fn topped_up_while_watched() {
    let mut jar = 3u32;
    let level = &jar;
    jar += 2;
    println!("{}", level);
}

fn topped_up_while_lent_out() {
    let mut jar = 3u32;
    let pourer = &mut jar;
    jar += 2;
    *pourer += 1;
}

fn read_while_lent_out() {
    let mut jar = 3u32;
    let pourer = &mut jar;
    let seen = jar;
    *pourer += seen;
}

// allowed: the loan is over by the time the jar is filled again
fn refilled_afterwards() {
    let mut jar = 3u32;
    let level = &jar;
    println!("{}", level);
    jar = 10;
    let pourer = &mut jar;
    *pourer += 1;
    jar += 1;
    println!("{}", jar);
}

fn a_part_written_while_all_is_lent() {
    let mut scale = (1u32, 2u32);
    let both = &scale;
    scale.0 = 5;
    println!("{:?}", both);
}

fn all_written_while_a_part_is_lent() {
    let mut scale = (1u32, 2u32);
    let left = &scale.0;
    scale = (5, 6);
    println!("{}", left);
}

// allowed: one pan is lent, and it is the other that is written to
fn the_other_part_written() {
    let mut scale = (1u32, 2u32);
    let left = &scale.0;
    scale.1 = 9;
    println!("{} {}", left, scale.1);
}

fn a_part_read_while_all_is_lent_out() {
    let mut shelf = (4u32, 5u32, 6u32);
    let all = &mut shelf;
    let middle = shelf.1;
    all.0 = middle;
}

fn a_slot_written_while_the_row_is_lent() {
    let mut row = [1u32, 2, 3];
    let all = &row;
    row[0] = 7;
    println!("{:?}", all);
}

fn a_slot_written_while_another_is_lent() {
    let mut row = [1u32, 2, 3];
    let last = &row[2];
    row[0] = 7;
    println!("{}", last);
}

fn given_away_while_lent() {
    let name = String::from("rye");
    let label = &name;
    let taken = name;
    println!("{} {}", label, taken);
}

fn swallowed_while_lent() {
    let name = String::from("spelt");
    let label = &name;
    let n = swallow(name);
    println!("{} {}", label, n);
}

fn the_box_refilled_while_its_inside_is_lent() {
    let mut tin = Box::new(4u32);
    let inside = &*tin;
    tin = Box::new(5);
    println!("{}", inside);
}

fn main() {
    refilled_while_watched();
    topped_up_while_watched();
    topped_up_while_lent_out();
    read_while_lent_out();
    refilled_afterwards();
    a_part_written_while_all_is_lent();
    all_written_while_a_part_is_lent();
    the_other_part_written();
    a_part_read_while_all_is_lent_out();
    a_slot_written_while_the_row_is_lent();
    a_slot_written_while_another_is_lent();
    given_away_while_lent();
    swallowed_while_lent();
    the_box_refilled_while_its_inside_is_lent();
}
