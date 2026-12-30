// What a trait's method hands back holds what the method was lent, or what
// was in it, and a value that is made anew holds neither.
use std::borrow::Borrow;
use std::ops::Deref;

fn a_clone_of_a_part() {
    let part;
    {
        let text = String::from("keel");
        part = (&text[..]).clone();
    }
    println!("{}", part);
}

fn a_clone_of_a_row_of_parts() {
    let parts;
    {
        let text = String::from("keel");
        parts = vec![&text[..]].clone();
    }
    println!("{:?}", parts);
}

fn a_part_owned() {
    let owned;
    {
        let text = String::from("keel");
        owned = (&text[..]).to_owned();
    }
    println!("{}", owned);
}

fn the_larger_of_two() {
    let last;
    {
        let text = String::from("keel");
        last = (&text[..]).max("mast");
    }
    println!("{}", last);
}

fn given_away() {
    let one = String::from("keel");
    let last = one.max("mast".to_string());
    println!("{} {}", one, last);
}

fn seen_as_text() {
    let seen: &str;
    {
        let text = String::from("keel");
        seen = text.as_ref();
    }
    println!("{}", seen);
}

fn borrowed_as_text() {
    let seen: &str;
    {
        let text = String::from("keel");
        seen = text.borrow();
    }
    println!("{}", seen);
}

fn come_to() {
    let row;
    {
        let boxed = Box::new(vec![1, 2]);
        row = boxed.deref();
    }
    println!("{:?}", row);
}

fn put_in_a_row() {
    let mut row: Vec<&str> = Vec::new();
    {
        let text = String::from("keel mast");
        row.extend(text.split(' '));
    }
    println!("{:?}", row);
}

fn changed_while_seen() {
    let mut row = vec![1, 2];
    let seen: &[i32] = row.as_ref();
    row.push(3);
    println!("{:?}", seen);
}

fn cloned_from_itself() {
    let mut text = String::from("keel");
    let lent = &text;
    text.clone_from(lent);
}

fn main() {}
