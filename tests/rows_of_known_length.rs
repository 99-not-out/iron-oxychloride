// Pieces of a row whose length is part of their type, and parts of a row that
// are taken out of it.
use std::collections::{BTreeMap, BTreeSet, BinaryHeap, HashMap, HashSet, LinkedList};
use std::rc::{Rc, Weak};

const PAIR: usize = 2;

fn heading(packet: &[u8]) -> Option<(u8, u16, &[u8])> {
    let (&[kind, high, low], rest) = packet.split_first_chunk::<3>()?;
    let length = u16::from_be_bytes([high, low]);
    Some((kind, length, rest))
}

fn checksum(packet: &[u8]) -> Result<u32, String> {
    let tail: &[u8; 4] = packet.last_chunk().ok_or("too short")?;
    Ok(u32::from_le_bytes(*tail))
}

fn chunks() {
    let packet = [7, 1, 2, 9, 8, 0, 0, 1];
    println!("{:?} {:?}", heading(&packet), heading(&packet[..2]));
    println!("{:?} {:?}", checksum(&packet), checksum(&[1]));
    println!(
        "{:?} {:?}",
        packet.first_chunk::<2>(),
        packet.first_chunk::<9>()
    );
    println!("{:?}", packet.split_last_chunk::<2>());

    let row = [2, 1, 3, 4, 60, 0, 0];
    let (pairs, left) = row.as_chunks::<2>();
    println!(
        "{pairs:?} {left:?} {}",
        pairs.iter().map(|[a, b]| a * b).sum::<i32>()
    );
    let (left, threes) = row.as_rchunks::<3>();
    println!("{left:?} {threes:?}");
    let rising = row
        .array_windows()
        .filter(|[a, b, c]| a < b && b < c)
        .count();
    println!("{rising}");

    let grid = [[1, 2], [3, 4], [5, 6]];
    println!("{:?} {}", grid.as_flattened(), grid.as_flattened().len());
    let whole: Option<&[u8; 8]> = packet.as_array();
    println!("{:?} {:?}", whole.map(|p| p[0]), packet.as_array::<7>());

    let mut slots = [40, 20, 30, 10];
    println!("{:?} {:?}", slots.first_chunk::<PAIR>(), slots.first_chunk::<{ PAIR + 1 }>());
    let [first, second] = slots[1..3].try_into().unwrap();
    println!("{}", first * second);
    let [a, _, c, _] = slots.each_mut();
    *a += *c;
    println!("{slots:?}");
}

fn taken_off() {
    let mut steps: Vec<i32> = (1..=10).collect();
    let even: Vec<i32> = steps.extract_if(.., |n| *n % 2 == 0).collect();
    println!("{even:?} {steps:?}");
    let taken: Vec<i32> = steps.splice(1..3, [30, 31, 32, 33]).collect();
    println!("{taken:?} {steps:?}");
    steps.splice(..0, vec![-1, 0]);
    steps.splice(7.., std::iter::empty());
    println!("{steps:?}");
    let big: Vec<i32> = steps.extract_if(2.., |n| *n > 30).take(2).collect();
    println!("{big:?} {steps:?}");
}

fn kept_by_key() {
    let mut stock: BTreeMap<&str, u32> =
        BTreeMap::from([("fig", 3), ("nut", 0), ("oat", 7), ("pea", 0)]);
    let gone: Vec<_> = stock.extract_if(.., |_, n| *n == 0).collect();
    println!("{gone:?} {stock:?}");

    let mut marks: HashMap<u8, char> = (1..=6).zip('a'..).collect();
    let mut odd: Vec<_> = marks.extract_if(|n, _| n % 2 == 1).collect();
    odd.sort();
    println!("{odd:?} {}", marks.len());
    if let [Some(two), None, Some(six)] = marks.get_disjoint_mut([&2, &3, &6]) {
        std::mem::swap(two, six);
    }
    println!("{} {}", marks[&2], marks[&6]);
    marks.shrink_to(1);
    println!(
        "{} {}",
        marks.capacity() >= 3,
        marks.try_reserve(10).is_ok()
    );

    let mut seen: HashSet<i32> = (0..8).collect();
    println!(
        "{}",
        seen.extract_if(|n| *n > 5).map(|n| n * 10).sum::<i32>()
    );
    let mut tree: BTreeSet<i32> = (0..8).collect();
    println!(
        "{:?} {tree:?}",
        tree.extract_if(2..6, |n| n % 3 == 0).collect::<Vec<_>>()
    );
    println!("{} {}", seen.capacity() >= seen.len(), seen.len());

    let mut chain: LinkedList<u8> = (1..=5).collect();
    println!(
        "{:?} {chain:?}",
        chain.extract_if(|n| *n > 3).collect::<Vec<_>>()
    );
}

fn on_top() {
    let mut heap = BinaryHeap::from([4, 9, 2]);
    if let Some(mut top) = heap.peek_mut() {
        *top = 1;
    }
    println!("{:?}", heap.peek());
    if let Some(top) = heap.peek_mut() {
        println!("{}", *top);
        println!("{}", std::collections::binary_heap::PeekMut::pop(top));
    }
    println!(
        "{:?} {}",
        heap.into_sorted_vec(),
        BinaryHeap::<u8>::new().peek_mut().is_none()
    );
}

struct Branch {
    name: String,
    parent: Weak<Branch>,
}

fn shared() {
    let root = Rc::new_cyclic(|me: &Weak<Branch>| {
        println!("{}", me.upgrade().is_none());
        Branch {
            name: "root".into(),
            parent: me.clone(),
        }
    });
    println!(
        "{} {} {}",
        root.parent.upgrade().unwrap().name,
        Rc::strong_count(&root),
        Rc::weak_count(&root)
    );
    let kept: &'static mut Vec<i32> = Box::leak(Box::new(vec![1]));
    kept.push(2);
    let count: &'static mut i32 = Box::leak(Box::new(5));
    *count += kept.len() as i32;
    println!("{kept:?} {count}");
    let mut row = vec![1, 2];
    *row.push_mut(3) += 10;
    *row.insert_mut(0, 7) *= 2;
    println!("{row:?}");
}

fn main() {
    chunks();
    taken_off();
    kept_by_key();
    on_top();
    shared();
}
