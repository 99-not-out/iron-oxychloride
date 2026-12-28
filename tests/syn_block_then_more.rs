// A statement that begins with a block, or with what ends in one -- an `if`,
// a `match`, a loop -- ends where the block does: unless a `.` or a `?`
// carries it on, and then it is an expression like any other, with the
// operators and the casts that follow. So is the body of a `match` arm.

use std::ops::Range;

struct Kiln {
    shelves: Vec<u32>,
    firings: u32,
}

fn glaze_coats(ware: i32) -> i32 {
    match ware {
        0 => 10i32,
        _ => -20,
    }
    .abs() + 1
}

fn cone(hot: bool) -> u64 {
    if hot { 3u32 } else { 4 }.pow(2) as u64
}

fn is_bisque(ware: i32) -> bool {
    match ware { 0 => 1i32, _ => 2 }.max(0) == 1
}

fn shelf_span(tall: bool) -> Range<u32> {
    if tall { 2u32 } else { 1 }.min(4)..6
}

fn stacked(text: &str) -> Result<i32, String> {
    let pots = match text.parse::<i32>() {
        Ok(n) if n >= 0 => Ok(n),
        Ok(_) => Err(String::from("fewer than none")),
        Err(_) => Err(format!("`{text}` is no number")),
    }? * 2 + 1;
    Ok(pots)
}

fn doubled(text: &str) -> Result<i32, String> {
    match text.parse::<i32>() {
        Ok(n) => Ok(n),
        Err(_) => Err(String::from("unread")),
    }? * 2;
    if text.len() > 1 { Ok(text.len() as i32) } else { Err(String::from("short")) }? + 40;
    Ok(text.len() as i32)
}

fn found_at(marks: &[u32]) -> u32 {
    let mut at = 0;
    'seek: loop {
        if marks[at] > 5 {
            break 'seek at as u32;
        }
        at += 1;
    }
    .pow(2) - 1
}

// What ends at its block still ends there: `-1` is what the function gives,
// `*slot` a place that is assigned to, and `[..]` and `(..)` are an array and
// a tuple of their own.
fn cooled(kiln: &mut Kiln, opened: bool) -> i32 {
    let slot = &mut kiln.firings;
    if opened { println!("the door is open"); } else { println!("the door is shut"); }
    *slot += 5;
    match opened { true => println!("cooling"), false => println!("holding") }
    [1, 2].len();
    for shelf in kiln.shelves.iter() { print!("{shelf} "); }
    (println!("shelves"), 2).1;
    if opened {}
    -1
}

fn main() {
    println!("{} {}", glaze_coats(0), glaze_coats(7));
    println!("{} {}", cone(true), cone(false));
    println!("{} {}", is_bisque(0), is_bisque(3));
    println!("{:?} {:?}", shelf_span(true), shelf_span(false));
    println!("{:?} {:?} {:?}", stacked("4"), stacked("-4"), stacked("four"));
    println!("{:?} {:?} {:?}", doubled("12"), doubled("x"), doubled("7"));
    println!("{}", found_at(&[1, 3, 8, 9]));

    let mut kiln = Kiln { shelves: vec![4, 0, 7], firings: 0 };

    // statements of their own, whose values go nowhere
    match kiln.shelves.len() { 3 => 1usize, _ => 0 }.max(2) + 1;
    unsafe { kiln.shelves.len() }.max(1) * 2;
    { kiln.shelves.len() }.min(9) - 1;

    // and one that changes something: the block gives the place
    { &mut kiln }.firings += 2;
    if kiln.firings > 1 { &mut kiln } else { unreachable!() }.shelves[1] += 30;
    match kiln.firings { 2 => &mut kiln, _ => unreachable!() }.shelves[0] *= 2;
    println!("{:?} {}", kiln.shelves, kiln.firings);

    // the body of an arm
    let ware = 3;
    let coats = match ware {
        0 => 1,
        1 => if kiln.firings > 0 { 6 } else { 7 }.max(1) * 10,
        2 => { kiln.firings }.pow(2) as i32 - 1,
        _ => match ware { 3 => 4i32, _ => 5 }.abs() + 1,
    };
    let rested = match ware {
        3 => match coats { 5 => "five", _ => "some" }.len() + 1 == 5,
        _ => false
    };
    println!("{} {}", coats, rested);

    println!("{}", cooled(&mut kiln, true));
    println!("{}", kiln.firings);
}
