// A range is a value of its own where a type says so: `Range<T>` has its two ends for fields,
// can be handed about, compared and shown, and is the iterator that the range written out is.

use std::collections::HashSet;
use std::ops::{Range, RangeInclusive};

struct Column {
    title: &'static str,
    cells: Range<usize>,
}

fn width(cells: Range<usize>) -> usize {
    cells.end - cells.start
}

fn overlap(a: &Range<usize>, b: &Range<usize>) -> bool {
    a.start < b.end && b.start < a.end
}

fn halves(whole: Range<usize>) -> (Range<usize>, Range<usize>) {
    let middle = whole.start + (whole.end - whole.start) / 2;
    (whole.start..middle, middle..whole.end)
}

fn vowels_between() -> RangeInclusive<char> {
    'a'..='i'
}

fn total(numbers: Range<u32>) -> u32 {
    numbers.sum()
}

fn widest(columns: &[Column]) -> Option<&Column> {
    columns.iter().max_by_key(|column| column.cells.end - column.cells.start)
}

fn advance(steps: &mut Range<i64>) -> Option<i64> {
    steps.next()
}

fn main() {
    // the two ends are fields
    let mut cells: Range<usize> = 2..7;
    println!("{} {} {:?}", cells.start, cells.end, cells);
    cells.start += 1;
    cells.end = 10;
    println!("{:?} {}", cells, width(cells.clone()));

    // a range written where one is wanted
    println!("{} {} {}", width(3..8), overlap(&(0..4), &(3..9)), overlap(&(0..3), &(3..9)));
    let (left, right) = halves(0..9);
    println!("{:?} {:?}", left, right);
    println!("{} {} {}", left == (0..4), left.clone() == right, left != right);

    // what a range can be asked
    println!("{} {} {} {}", cells.contains(&3), cells.contains(&10), cells.is_empty(), cells.len());
    let nothing: Range<i32> = 5..5;
    let backwards: Range<i32> = 5..1;
    println!("{} {} {} {}", nothing.is_empty(), backwards.is_empty(), backwards.len(), backwards.contains(&3));

    // a range is an iterator
    for cell in left.clone() {
        print!("{} ", cell);
    }
    println!();
    let squares: Vec<usize> = right.clone().map(|n| n * n).collect();
    let turned: Vec<usize> = right.clone().rev().collect();
    let evens: Vec<usize> = right.clone().filter(|n| n % 2 == 0).collect();
    println!("{:?} {:?} {:?} {}", squares, turned, evens, total(1..5));
    let mut steps = right.clone();
    println!("{:?} {:?} {:?} {}", steps.next(), steps.next_back(), steps, steps.len());
    println!("{:?} {:?} {:?}", steps.nth(1), steps, steps.clone().last());
    let found = steps.find(|n| *n > 5);
    println!("{:?} {:?}", found, steps);
    println!("{:?} {:?} {:?}", steps.next(), steps.next(), steps);
    let mut count: Range<i64> = -2..1;
    println!("{:?} {:?} {:?} {:?} {:?}", advance(&mut count), advance(&mut count), advance(&mut count), advance(&mut count), count);
    let stepped: Vec<u32> = (0..10 as u32).step_by(3).collect();
    let by_value: Range<u32> = 0..10;
    let stepped_too: Vec<u32> = by_value.step_by(4).collect();
    println!("{:?} {:?}", stepped, stepped_too);

    // a field of a struct, and what is in a Vec
    let column = Column { title: "name", cells: 4..9 };
    println!("{} {:?} {}", column.title, column.cells, &"abcdefghijkl"[column.cells.clone()]);
    let columns = vec![Column { title: "id", cells: 0..3 }, column, Column { title: "age", cells: 9..12 }];
    println!("{:?}", widest(&columns).map(|column| column.title));
    let spans: Vec<Range<usize>> = vec![0..2, 2..5, 5..9];
    let widths: Vec<usize> = spans.iter().map(|span| span.end - span.start).collect();
    println!("{:?} {:?} {:?}", spans, widths, spans.iter().position(|span| span.contains(&4)));
    let Range { start, end } = spans[1].clone();
    println!("{} {}", start, end);
    let made = Range { start: 1.5, end: 2.5 };
    println!("{:?} {} {}", made, made.contains(&2.0), made.contains(&2.5));

    // a range that says where: of a slice, a Vec, a String
    let numbers = vec![10, 20, 30, 40, 50, 60];
    let middle: Range<usize> = 1..4;
    println!("{:?} {}", &numbers[middle.clone()], numbers[middle.clone()].iter().sum::<i32>());
    let row = [1.5, 2.5, 3.5, 4.5];
    println!("{:?} {:?}", &row[middle.clone()], &"préface"[middle.clone()]);
    let mut shrinking = numbers.clone();
    let taken: Vec<i32> = shrinking.drain(middle).collect();
    println!("{:?} {:?}", taken, shrinking);

    // the range that has its last
    let through: RangeInclusive<usize> = 1..=3;
    println!("{:?} {} {} {} {}", through, through.start(), through.end(), through.contains(&3), through.contains(&4));
    println!("{:?} {:?} {}", &numbers[through.clone()], through.clone().collect::<Vec<usize>>(), through.is_empty());
    println!("{} {:?}", through == (1..=3), through.clone().into_inner());
    let mut text = String::from("hello, world");
    let cut: RangeInclusive<usize> = 0..=6;
    let head = text[cut.clone()].to_string();
    text.replace_range(cut, "");
    println!("{:?} {:?}", head, text);
    text.replace_range(1..3, "ORL");
    text.replace_range(..1, "W");
    text.replace_range(5.., "D!");
    println!("{:?}", text);
    let letters: String = vowels_between().filter(|c| "aeiou".contains(*c)).collect();
    let down: String = vowels_between().rev().step_by(2).collect();
    println!("{} {} {:?}", letters, down, vowels_between());
    let mut last_two: RangeInclusive<u8> = 254..=255;
    println!("{:?} {:?} {:?} {:?} {}", last_two.next(), last_two.next(), last_two.next(), last_two, last_two.is_empty());
    let mut from_both: RangeInclusive<i32> = 1..=4;
    println!("{:?} {:?} {:?} {:?}", from_both.next_back(), from_both.next(), from_both, from_both.clone().count());
    let empty: RangeInclusive<i32> = 3..=2;
    println!("{:?} {} {:?}", empty, empty.is_empty(), empty.clone().next());

    // what the library gives every such struct
    let unset: Range<u32> = Default::default();
    let mut seen: HashSet<Range<u8>> = HashSet::new();
    seen.insert(0..4);
    seen.insert(4..9);
    println!("{:?} {} {} {}", unset, seen.contains(&(0..4)), seen.contains(&(0..5)), seen.insert(4..9));
    let maybe: Option<Range<usize>> = Some(3..5);
    let fallen_back = maybe.clone().unwrap_or(0..0);
    let pair: (Range<u8>, RangeInclusive<char>) = (1..3, 'a'..='c');
    println!("{:?} {:?} {:#?}", maybe, fallen_back, pair);
    println!("[{:4?}] [{:<4?}] [{:02?}]", 1..3 as u8, pair.0, pair.0);
}
