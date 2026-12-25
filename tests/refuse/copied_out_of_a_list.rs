// A reference that is copied out of a list by its number is still a loan of
// what it refers to, though it is none of the list: the list can go, and
// what was lent cannot.

use std::collections::HashMap;

fn sung_too_late() -> usize {
    let kept;
    {
        let verse = String::from("first light");
        let verses = vec![verse.as_str()];
        kept = verses[0];
    }
    kept.len()
}

fn rewritten_under_it() {
    let mut verse = "first light".to_string();
    let verses = vec![verse.as_str()];
    let opening = verses[0];
    verse.push('!');
    println!("{}", opening);
}

fn looked_up_too_late() -> usize {
    let kept;
    {
        let verse = String::from("evening");
        let mut by_number = HashMap::new();
        by_number.insert(4u32, verse.as_str());
        kept = by_number[&4];
    }
    kept.len()
}

fn handed_back_out_of_it() -> &'static str {
    let verse = String::from("evening");
    let verses = vec![verse.as_str()];
    verses[0]
}

fn out_of_a_list_of_lists() -> usize {
    let kept;
    {
        let verse = String::from("noon");
        let books = vec![vec![verse.as_str()]];
        kept = books[0][0];
    }
    kept.len()
}

fn main() {
    println!("{}", sung_too_late());
    rewritten_under_it();
    println!("{}", looked_up_too_late());
    println!("{}", handed_back_out_of_it());
    println!("{}", out_of_a_list_of_lists());
}
