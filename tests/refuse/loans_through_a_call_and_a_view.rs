// A method of `str` or of a slice, called on the `&String`, the `&Vec` or the
// `&mut` of one that another call has just handed over: what it gives is lent
// by what that call was lent.

use std::cell::RefCell;
use std::collections::HashMap;

struct Hold {
    crates: Vec<u32>,
    label: String,
}

impl Hold {
    fn crates(&self) -> &Vec<u32> {
        &self.crates
    }
    fn crates_mut(&mut self) -> &mut Vec<u32> {
        &mut self.crates
    }
    fn label(&self) -> &String {
        &self.label
    }
}

fn trimmed(mut names: HashMap<u32, String>) {
    let name = names.get(&1).unwrap().trim();
    names.clear();
    println!("{name}");
}

fn first_of_the_last(mut rows: Vec<Vec<u32>>) {
    for cell in rows.last_mut().unwrap().iter_mut() {
        *cell += 1;
        rows.push(Vec::new());
    }
}

fn made_here() -> &'static str {
    let mut name: Option<String> = None;
    name.get_or_insert(String::from("wake ")).trim()
}

fn of_a_method(hold: &mut Hold) {
    let first = hold.crates().first();
    hold.crates.push(4);
    println!("{first:?}");
}

fn of_a_method_to_change(hold: &mut Hold) {
    for each in hold.crates_mut().iter_mut() {
        *each += 1;
        hold.crates.clear();
    }
}

fn words(hold: &mut Hold) {
    let words = hold.label().split(' ');
    hold.label.clear();
    println!("{}", words.count());
}

fn of_an_entry(mut rows: HashMap<u32, Vec<u32>>) {
    let row = rows.entry(1).or_default().iter();
    rows.clear();
    println!("{}", row.count());
}

fn of_an_option(mut name: Option<String>) {
    let shown = name.as_ref().unwrap().trim();
    name = None;
    println!("{shown} {name:?}");
}

fn of_a_cell(mut cell: RefCell<Vec<u32>>) {
    let row = cell.get_mut().iter_mut();
    cell.borrow_mut().push(1);
    println!("{}", row.count());
}

fn gone_through(rows: &mut Vec<u32>) {
    for each in rows.into_iter() {
        if *each == 1 {
            rows.push(2);
        }
    }
}

fn a_map_gone_through(prices: &mut HashMap<u32, u32>) {
    for (name, _) in prices.into_iter() {
        prices.remove(name);
    }
}

fn a_copy_of_the_way_through(mut rows: Vec<u32>) {
    let found = rows.iter().clone().find(|x| **x > 1);
    rows.clear();
    println!("{found:?}");
}

fn copied_in(mut coast: String) {
    let mut places: Vec<&str> = Vec::new();
    {
        let more: Vec<&str> = vec![&coast];
        places.extend(&more);
    }
    coast.clear();
    println!("{places:?}");
}

fn put_in() {
    let mut places: Vec<&String> = Vec::new();
    {
        let more: Vec<String> = vec![String::from("ness")];
        places.extend(&more);
    }
    println!("{places:?}");
}

fn main() {}
