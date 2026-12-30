// What is made From something that was lent is lent as that was.
use std::collections::{BTreeSet, BinaryHeap, HashMap, LinkedList, VecDeque};

struct Label<'a> {
    text: &'a str,
}

impl<'a> From<&'a str> for Label<'a> {
    fn from(text: &'a str) -> Self {
        Label { text }
    }
}

impl<'a> TryFrom<&'a String> for Label<'a> {
    type Error = ();
    fn try_from(text: &'a String) -> Result<Self, ()> {
        Ok(Label { text })
    }
}

fn a_row_of_an_array() {
    let row;
    {
        let text = String::from("keel");
        row = Vec::from([&text[..]]);
    }
    println!("{:?}", row);
}

fn a_queue_of_an_array() {
    let queue;
    {
        let text = String::from("keel");
        queue = VecDeque::from([&text[..]]);
    }
    println!("{:?}", queue);
}

fn a_queue_of_a_row() {
    let queue;
    {
        let text = String::from("keel");
        queue = VecDeque::from(vec![&text[..]]);
    }
    println!("{:?}", queue);
}

fn a_heap() {
    let heap;
    {
        let text = String::from("keel");
        heap = BinaryHeap::from([&text[..]]);
    }
    println!("{:?}", heap.len());
}

fn a_list() {
    let list;
    {
        let text = String::from("keel");
        list = LinkedList::from([&text[..]]);
    }
    println!("{:?}", list);
}

fn a_table() {
    let table;
    {
        let text = String::from("keel");
        table = HashMap::from([(1, &text[..])]);
    }
    println!("{:?}", table);
}

fn a_set() {
    let set;
    {
        let text = String::from("keel");
        set = BTreeSet::from([&text[..]]);
    }
    println!("{:?}", set);
}

fn after_a_dot() {
    let queue: VecDeque<&str>;
    {
        let text = String::from("keel");
        queue = [&text[..]].into();
    }
    println!("{:?}", queue);
}

fn of_what_is_gone_through() {
    let queue;
    {
        let text = String::from("keel");
        queue = VecDeque::from_iter([&text[..]]);
    }
    println!("{:?}", queue);
}

fn the_programs_own() {
    let label;
    {
        let text = String::from("keel");
        label = Label::from(&text[..]);
    }
    println!("{}", label.text);
}

fn the_programs_own_after_a_dot() {
    let label: Label;
    {
        let text = String::from("keel");
        label = text.as_str().into();
    }
    println!("{}", label.text);
}

fn the_programs_own_tried() {
    let label;
    {
        let text = String::from("keel");
        label = Label::try_from(&text);
    }
    println!("{}", label.unwrap().text);
}

fn changed_while_held() {
    let mut depth = 3;
    let held = Some(Box::from(&depth));
    depth += 1;
    println!("{:?}", held);
}

// What is made anew holds nothing.
fn made_anew() {
    let (owned, bytes, copies);
    {
        let text = String::from("keel");
        owned = String::from(&text[..]);
        bytes = Vec::from(&text[..]);
        copies = Vec::from(&[1, 2][..]);
    }
    println!("{} {:?} {:?}", owned, bytes, copies);
}

fn main() {}
