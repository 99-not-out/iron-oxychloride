// A LinkedList is split no further along than its end.

use std::collections::LinkedList;

fn main() {
    let mut row: LinkedList<bool> = LinkedList::from([true, false]);
    let tail = row.split_off(2);
    println!("{:?} {:?}", row, tail);
    let tail = row.split_off(3);
    println!("{:?} {:?}", row, tail);
}
