// What a method hands back can be a loan of what it was called on: a
// reference to an element, a view of a string, an iterator, a guard. What it
// was called on is lent for as long as that is still used. Each function is a
// case of its own.

use std::cell::RefCell;
use std::collections::HashMap;

fn the_first_kept_while_more_is_added() {
    let mut shelf = vec![3u32, 4];
    let first = shelf.first();
    shelf.push(5);
    println!("{:?}", first);
}

fn gone_over_and_added_to() {
    let mut shelf = vec![3u32, 4];
    for book in shelf.iter() {
        shelf.push(*book);
    }
}

fn an_iterator_kept_while_more_is_added() {
    let mut shelf = vec![3u32, 4];
    let mut books = shelf.iter();
    shelf.push(5);
    books.next();
}

fn matched_and_then_added_to() {
    let mut shelf = vec![3u32, 4];
    if let Some(book) = shelf.first() {
        shelf.push(5);
        println!("{}", book);
    }
}

fn a_view_of_text_kept_while_it_grows() {
    let mut title = String::from("tides");
    let seen = title.as_str();
    title.push('!');
    println!("{}", seen);
}

fn trimmed_and_then_cleared() {
    let mut title = String::from("  tides ");
    let trimmed = title.trim();
    title.clear();
    println!("{}", trimmed);
}

fn looked_up_and_then_put_in() {
    let mut pages: HashMap<u32, u32> = HashMap::new();
    let found = pages.get(&1);
    pages.insert(2, 3);
    println!("{:?}", found);
}

fn an_entry_kept_while_all_is_cleared() {
    let mut pages: HashMap<u32, u32> = HashMap::new();
    let count = pages.entry(1).or_insert(0);
    pages.clear();
    *count += 1;
}

fn given_away_while_a_guard_is_out() {
    let cell = RefCell::new(1u32);
    let guard = cell.borrow_mut();
    drop(cell);
    drop(guard);
}

fn replaced_while_a_guard_is_out() {
    let mut cell = RefCell::new(1u32);
    let guard = cell.borrow();
    cell = RefCell::new(2);
    drop(guard);
}

fn the_last_unwrapped_and_kept() {
    let mut shelf = vec![3u32];
    let last = shelf.last_mut().unwrap();
    shelf.push(4);
    *last += 1;
}

fn collected_and_then_added_to() {
    let mut shelf = vec![3u32];
    let all: Vec<&u32> = shelf.iter().collect();
    shelf.push(4);
    println!("{:?}", all);
}

fn the_next_kept() {
    let mut shelf = vec![3u32];
    let next = shelf.iter().next();
    shelf.push(4);
    println!("{:?}", next);
}

fn the_last_seen_kept_from_a_loop() {
    let mut shelf = vec![3u32];
    let mut seen = None;
    for book in &shelf {
        seen = Some(book);
    }
    shelf.push(4);
    println!("{:?}", seen);
}

fn words_kept_while_the_text_is_cleared() {
    let mut title = String::from("spring tides");
    let words: Vec<&str> = title.split(' ').collect();
    title.clear();
    println!("{:?}", words);
}

fn a_slot_looked_into_and_then_emptied() {
    let mut slot = Some(3u32);
    let inside = slot.as_mut();
    slot = None;
    if let Some(n) = inside {
        *n += 1;
    }
}

fn a_slice_kept_while_all_is_cleared() {
    let mut shelf = vec![3u32];
    let row = shelf.as_slice();
    shelf.clear();
    println!("{:?}", row);
}

fn the_greatest_kept() {
    let mut shelf = vec![3u32, 9];
    let greatest = shelf.iter().max();
    shelf.push(4);
    println!("{:?}", greatest);
}

fn lines_gone_over_and_added_to() {
    let mut text = String::from("ebb\nflow");
    for line in text.lines() {
        text.push_str(line);
    }
}

fn numbered_and_then_added_to() {
    let mut shelf = vec![3u32];
    let numbered = shelf.iter().enumerate();
    shelf.push(4);
    for (at, book) in numbered {
        println!("{} {}", at, book);
    }
}

fn an_array_written_to_before_it_is_gone_over() {
    let mut row = [3u32, 4];
    let books = row.iter();
    row[0] = 5;
    for book in books {
        println!("{}", book);
    }
}

fn letters_kept_while_more_are_added() {
    let mut title = String::from("ebb");
    let mut letters = title.chars();
    title.push('s');
    letters.next();
}

fn unwrapped_and_kept() {
    let mut shelf = vec![3u32];
    let maybe = Some(&shelf);
    let it = maybe.unwrap();
    shelf.push(4);
    println!("{:?}", it);
}

fn the_other_if_there_is_none() {
    let mut shelf = vec![3u32];
    let none: Option<&Vec<u32>> = None;
    let it = none.unwrap_or(&shelf);
    shelf.push(4);
    println!("{:?}", it);
}

fn kept_in_a_box() {
    let mut shelf = vec![3u32];
    let boxed = Box::new(&shelf);
    shelf.push(4);
    println!("{:?}", boxed);
}

fn main() {
    the_first_kept_while_more_is_added();
    gone_over_and_added_to();
    an_iterator_kept_while_more_is_added();
    matched_and_then_added_to();
    a_view_of_text_kept_while_it_grows();
    trimmed_and_then_cleared();
    looked_up_and_then_put_in();
    an_entry_kept_while_all_is_cleared();
    given_away_while_a_guard_is_out();
    replaced_while_a_guard_is_out();
    the_last_unwrapped_and_kept();
    collected_and_then_added_to();
    the_next_kept();
    the_last_seen_kept_from_a_loop();
    words_kept_while_the_text_is_cleared();
    a_slot_looked_into_and_then_emptied();
    a_slice_kept_while_all_is_cleared();
    the_greatest_kept();
    lines_gone_over_and_added_to();
    numbered_and_then_added_to();
    an_array_written_to_before_it_is_gone_over();
    letters_kept_while_more_are_added();
    unwrapped_and_kept();
    the_other_if_there_is_none();
    kept_in_a_box();
}
