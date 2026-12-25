// Does not compile: what a function hands back is lent for as long as the
// caller keeps it, and so it is lent on every way on from where it was lent,
// the ways that do not hand it back among them. (rustc has no way to tell
// the two apart yet.)
use std::collections::HashMap;

struct Frame<'a> {
    cell: &'a u32,
}

fn first_or_grown<'a>(comb: &'a mut Vec<u32>, full: bool) -> &'a u32 {
    let first = &comb[0];
    if full {
        return first;
    }
    comb.push(1);
    &comb[0]
}

fn found_or_made<'a>(hives: &'a mut HashMap<u32, String>, at: u32) -> &'a String {
    match hives.get(&at) {
        Some(found) => found,
        None => {
            hives.insert(at, String::from("empty"));
            &hives[&at]
        }
    }
}

fn read_or_raised<'a>(nectar: &'a mut u32, ripe: bool) -> &'a u32 {
    let seen = &*nectar;
    if ripe {
        return seen;
    }
    *nectar += 1;
    nectar
}

fn the_first_cell<'a>(comb: &'a mut Vec<u32>) -> &'a mut u32 {
    loop {
        if let Some(cell) = comb.get_mut(0) {
            return cell;
        }
        comb.push(1);
    }
}

fn framed<'a>(comb: &'a mut Vec<u32>, full: bool) -> Frame<'a> {
    let frame = Frame { cell: &comb[0] };
    if full {
        return frame;
    }
    comb.clear();
    Frame { cell: &7 }
}

fn named_or_marked<'a>(queen: &'a mut String, marked: bool) -> &'a str {
    let name = queen.as_str();
    if marked {
        return name;
    }
    queen.push('*');
    ""
}

fn counted(ripe: bool) -> &'static u32 {
    let mut cells = 5u32;
    let seen = &cells;
    if ripe {
        return seen;
    }
    cells += 1;
    &7
}

fn the_first_ripe<'a>(comb: &'a mut Vec<u32>) -> &'a u32 {
    let mut at = 0;
    loop {
        let cell = &comb[at];
        if *cell > 3 {
            return cell;
        }
        at += 1;
        if at == comb.len() {
            comb.push(9);
        }
    }
}

fn first_if_any<'a>(comb: &'a mut Vec<u32>) -> Option<&'a u32> {
    let first = comb.first();
    if first.is_some() {
        return first;
    }
    comb.push(1);
    comb.first()
}

fn one_or_the_other<'a>(near: &'a mut u32, far: &'a mut u32, pick: bool) -> &'a mut u32 {
    let first = &mut *near;
    if pick {
        return first;
    }
    let drawn = *near;
    *far += drawn;
    far
}

fn two_cells<'a>(comb: &'a mut Vec<u32>) -> &'a mut u32 {
    let cell = &mut comb[0];
    if *cell > 3 {
        return cell;
    }
    let next = &mut comb[1];
    next
}

fn main() {
    let mut comb = vec![1u32, 5];
    let mut hives = HashMap::new();
    let mut nectar = 2u32;
    let mut queen = String::from("ada");
    let mut far = 4u32;
    println!("{}", first_or_grown(&mut comb, true));
    println!("{}", found_or_made(&mut hives, 3));
    println!("{}", read_or_raised(&mut nectar, false));
    println!("{}", the_first_cell(&mut comb));
    println!("{}", framed(&mut comb, true).cell);
    println!("{}", named_or_marked(&mut queen, true));
    println!("{}", counted(true));
    println!("{}", the_first_ripe(&mut comb));
    println!("{:?}", first_if_any(&mut comb));
    println!("{}", one_or_the_other(&mut nectar, &mut far, true));
    println!("{}", two_cells(&mut comb));
}
