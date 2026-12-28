// An iterator is still there after a method that only borrows it: `rfind`
// and its like take `&mut self`, and what they left of the iterator can be
// gone through afterwards.

use std::str::Chars;

struct Reading<'a> {
    left: Chars<'a>,
}

impl<'a> Reading<'a> {
    // from the back, as far as a letter
    fn last_letter(&mut self) -> Option<char> {
        self.left.rfind(|c| c.is_alphabetic())
    }

    // and from the front
    fn first_digit(&mut self) -> Option<char> {
        self.left.find(|c| c.is_ascii_digit())
    }

    fn rest(self) -> String {
        self.left.collect()
    }
}

fn main() {
    let depths = vec![4, 9, 2, 7, 6, 3, 8];

    let mut back = depths.iter();
    let last_odd = back.rfind(|d| **d % 2 == 1);
    let before: Vec<_> = back.collect();
    println!("{:?}, and before it {:?}", last_odd, before);

    let mut both = depths.iter();
    let from_back = both.rfind(|d| **d > 6);
    let from_front = both.find(|d| **d > 6);
    let between: Vec<_> = both.collect();
    println!("{:?} {:?} {:?}", from_back, from_front, between);

    let mut ends = depths.iter();
    println!("{:?} {:?}", ends.nth(1), ends.nth_back(1));
    println!("{:?} {:?}", ends.next(), ends.next_back());
    println!("{} left", ends.len());

    let marks = vec![4, 9, 2, 7, 6, 3, 8, 5, 1, 12, 14, 13, 10, 11];
    let mut searched = marks.iter();
    println!("{:?}", searched.position(|m| *m == 2));
    println!("{:?}", searched.rposition(|m| *m == 10));
    println!("{}", searched.any(|m| *m == 3));
    println!("{}", searched.all(|m| *m > 4));
    println!("{:?}", searched.find_map(|m| if *m > 2 { Some(*m * 10) } else { None }));
    let one_more: Vec<_> = searched.by_ref().take(1).collect();
    println!("{:?} {:?} {:?}", one_more, searched.next(), searched.next());

    let mut reading = Reading { left: "12 fathoms, 30 feet".chars() };
    println!("{:?} {:?}", reading.last_letter(), reading.last_letter());
    println!("{:?} {:?}", reading.first_digit(), reading.first_digit());
    println!("{:?}", reading.rest());

    let mut range = 1..20;
    println!("{:?} {:?} {:?}", range.rfind(|n| n % 7 == 0), range.find(|n| n % 5 == 0), range);
}
