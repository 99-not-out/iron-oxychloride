// What `borrow` and `borrow_mut` hand back is a view of what they were asked
// of: the loan is held for as long as the view is used.
use std::borrow::{Borrow, BorrowMut};

fn main() {
    let mut name = String::from("ketch");
    let lent: &mut str = name.borrow_mut();
    name.push('!');
    println!("{}", lent.len());

    let mut row = vec![3u8, 1];
    let part: &mut [u8] = row.borrow_mut();
    row.push(2);
    part[0] = 9;

    let mut soundings = vec![4u32, 7];
    let read: &[u32] = soundings.borrow();
    soundings.clear();
    println!("{}", read.len());

    let mut berth = Box::new(5u8);
    let inside: &mut u8 = berth.borrow_mut();
    berth = Box::new(6);
    *inside += 1;
    println!("{berth}");
}
