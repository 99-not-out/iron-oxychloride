// A range that is kept, at its edges: one made by name, what `nth` and
// `next_back` leave of one that comes to the last value its type has, and
// what the searches leave of one that they went all through.

use std::ops::RangeInclusive;

fn main() {
    // made by name, it is the one that is written
    let made = RangeInclusive::new(1, 3);
    println!("{:?} {} {:?}", made, made == (1..=3), made.clone().collect::<Vec<i32>>());

    // counted
    let weeks = 1u8..=4;
    let none = 3u8..=2;
    println!("{} {}", weeks.len(), none.len());

    // the nth: in it, the last of it, and past it
    let mut tail = 1..=9;
    println!("{:?} {:?}", tail.nth(3), tail);
    let mut tail = 1..=3;
    println!("{:?} {:?}", tail.nth(2), tail);
    let mut tail = 1..=3;
    println!("{:?} {:?}", tail.nth(5), tail);
    let mut top = 250u8..=255;
    println!("{:?} {:?}", top.nth(5), top);
    let mut top = 250u8..=255;
    println!("{:?} {:?}", top.nth(9), top);
    let mut top = 250u8..=253;
    println!("{:?} {:?}", top.nth(5), top);

    // and from the back
    let mut back = 1..=9;
    println!("{:?} {:?}", back.nth_back(2), back);
    let mut back = 1..=3;
    println!("{:?} {:?}", back.nth_back(2), back);
    let mut back = 1..=3;
    println!("{:?} {:?}", back.nth_back(7), back);
    let mut floor = 0u8..=5;
    println!("{:?} {:?}", floor.nth_back(5), floor);
    let mut floor = 0u8..=5;
    println!("{:?} {:?}", floor.nth_back(9), floor);
    let mut floor = 0u8..=1;
    floor.next_back();
    println!("{:?} {:?}", floor.next_back(), floor);
    println!("{:?} {:?}", floor.next_back(), floor);
    let mut least = i8::MIN..=i8::MIN;
    println!("{:?} {:?}", least.next_back(), least);

    // a search that finds nothing goes all through, and leaves the range at its end
    let mut days = 1..=3;
    println!("{} {:?}", days.any(|n| n > 5), days);
    let mut days = 1..=3;
    println!("{} {:?}", days.all(|n| n > 0), days);
    let mut days = 1..=3;
    println!("{:?} {:?}", days.position(|n| n == 9), days);
    let mut days = 1..=3;
    println!("{:?} {:?}", days.find_map(|n| if n > 9 { Some(n * 2) } else { None }), days);
    let mut days = 1..=3;
    println!("{:?} {:?}", days.rfind(|n| *n > 9), days);
    let mut days = 1u8..=3;
    println!("{:?} {:?}", days.rposition(|n| n == 9), days);
    // one that finds something stops there
    let mut days = 1..=9;
    println!("{} {:?}", days.any(|n| n == 4), days);
    let mut days = 1..=9;
    println!("{} {:?}", days.all(|n| n < 3), days);
    let mut days = 1..=9;
    println!("{:?} {:?}", days.rfind(|n| *n == 7), days);
    let mut days = 1u8..=9;
    println!("{:?} {:?}", days.rposition(|n| n == 7), days);
    // and so in a range that stops short of its end
    let mut hours = 1..4;
    println!("{} {:?}", hours.any(|n| n > 5), hours);
    let mut hours = 1..4;
    println!("{:?} {:?}", hours.rfind(|n| *n > 9), hours);
    let mut hours = 1..9;
    println!("{:?} {:?}", hours.position(|n| n == 4), hours);

    // what has given its last has nothing in it: not even its end
    let mut spent = 1..=3;
    spent.find(|_| false);
    println!("{:?} {} {} {}", spent, spent.contains(&3), spent.contains(&2), spent.is_empty());
    let whole = 1..=3;
    println!("{} {} {}", whole.contains(&3), whole.contains(&4), whole.is_empty());
}
