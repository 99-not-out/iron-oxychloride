// VecDeque: a queue that grows and shrinks at both ends.

use std::collections::VecDeque;

#[derive(Debug, Clone, PartialEq, Default)]
struct Till {
    name: String,
    waiting: VecDeque<u32>,
}

struct Parcel(&'static str);

impl Drop for Parcel {
    fn drop(&mut self) {
        println!("  parcel {} gone", self.0);
    }
}

fn serve(till: &mut Till) -> Option<u32> {
    till.waiting.pop_front()
}

fn total(queue: &VecDeque<u32>) -> u32 {
    queue.iter().sum()
}

fn main() {
    // both ends
    let mut line: VecDeque<i32> = VecDeque::new();
    println!("{:?} {} {}", line, line.len(), line.is_empty());
    line.push_back(3);
    line.push_back(4);
    line.push_front(2);
    line.push_front(1);
    println!("{:?} {} {}", line, line.len(), line.is_empty());
    println!("{:?} {:?}", line.front(), line.back());
    println!("{:?} {:?}", line.pop_front(), line.pop_back());
    println!("{:?}", line);
    if let Some(first) = line.front_mut() {
        *first *= 10;
    }
    if let Some(last) = line.back_mut() {
        *last += 100;
    }
    println!("{:?}", line);
    line.clear();
    println!("{:?} {:?} {:?} {:?}", line.pop_front(), line.pop_back(), line.front(), line.back());

    // made from other things
    let from_vec = VecDeque::from(vec![5, 6, 7]);
    let from_array = VecDeque::from([8u8, 9]);
    let collected: VecDeque<char> = "queue".chars().collect();
    let roomy: VecDeque<String> = VecDeque::with_capacity(16);
    let turbo = (1..=4).map(|n| n * n).collect::<VecDeque<u64>>();
    println!("{:?} {:?} {:?} {:?} {:?}", from_vec, from_array, collected, roomy, turbo);
    let empty: VecDeque<u8> = Default::default();
    println!("{:?} {}", empty, empty == VecDeque::new());

    // by position
    let mut ring: VecDeque<i64> = (10..16).collect();
    println!("{} {} {:?} {:?}", ring[0], ring[5], ring.get(2), ring.get(6));
    ring[1] = -11;
    ring[4] += 1000;
    if let Some(slot) = ring.get_mut(3) {
        *slot = 0;
    }
    println!("{:?}", ring);
    ring.swap(0, 5);
    ring.insert(2, 77);
    println!("{:?}", ring);
    let (out, missing) = (ring.remove(1), ring.remove(40));
    println!("{:?} {:?} {:?}", out, missing, ring.remove(ring.len()));
    println!("{:?} {} {}", ring, ring.contains(&77), ring.contains(&-11));
    ring.truncate(4);
    println!("{:?}", ring);
    ring.rotate_left(1);
    println!("{:?}", ring);
    ring.rotate_right(2);
    println!("{:?}", ring);
    ring.resize(6, 1);
    println!("{:?}", ring);
    let swapped = ring.swap_remove_back(0);
    println!("{:?} {:?}", swapped, ring);
    let swapped = ring.swap_remove_front(3);
    println!("{:?} {:?}", swapped, ring);

    // walking over one
    let mut steps: VecDeque<u32> = VecDeque::from(vec![1, 2, 3, 4]);
    for step in &steps {
        print!("{} ", step);
    }
    println!();
    for step in &mut steps {
        *step += 1;
    }
    for step in steps.iter_mut() {
        *step *= 2;
    }
    println!("{:?} {}", steps, total(&steps));
    let backwards: Vec<u32> = steps.iter().rev().copied().collect();
    let doubled: VecDeque<u32> = steps.iter().map(|s| s * 2).collect();
    println!("{:?} {:?} {:?}", backwards, doubled, steps.iter().max());
    println!("{:?}", steps.iter().enumerate().filter(|(i, _)| i % 2 == 0).map(|(_, s)| *s).collect::<Vec<_>>());
    let mut seen = Vec::new();
    for step in steps.clone() {
        seen.push(step + 1);
    }
    println!("{:?} {}", seen, steps.len());
    let mut owned = steps.clone().into_iter();
    println!("{:?} {:?} {}", owned.next(), owned.next_back(), owned.len());
    while let Some(step) = steps.pop_front() {
        if step > 6 {
            steps.push_back(step - 5);
        }
        print!("{} ", step);
    }
    println!();

    // more than one at a time
    let mut left: VecDeque<&str> = VecDeque::from(["a", "b"]);
    let mut right = VecDeque::from(["c", "d", "e"]);
    left.append(&mut right);
    println!("{:?} {:?}", left, right);
    left.extend(["f", "g"]);
    left.extend(vec!["h"]);
    println!("{:?}", left);
    let tail = left.split_off(5);
    println!("{:?} {:?}", left, tail);
    let drained: Vec<&str> = left.drain(1..3).collect();
    println!("{:?} {:?}", drained, left);
    left.retain(|s| *s != "d");
    println!("{:?}", left);
    let all: String = left.drain(..).collect();
    println!("{:?} {:?}", all, left);

    // compared
    let a: VecDeque<i32> = VecDeque::from(vec![1, 2, 3]);
    let mut b = a.clone();
    println!("{} {}", a == b, a != b);
    b.push_front(0);
    println!("{} {} {}", a == b, a < b, a > b);
    println!("{} {} {}", a == vec![1, 2, 3], a == [1, 2, 3], a.iter().eq([1, 2, 3].iter()));
    println!("{:?}", a.iter().zip(b.iter()).map(|(x, y)| x + y).collect::<VecDeque<_>>());
    println!("{:?} {:?}", a.binary_search(&2), a.binary_search(&9));
    let mut flat = b.clone();
    flat.make_contiguous().sort_by(|x, y| y.cmp(x));
    println!("{:?} {:?}", flat, flat.as_slices().0);
    let back: Vec<i32> = flat.into();
    let again: VecDeque<i32> = back.clone().into();
    println!("{:?} {:?} {:?}", back, again, Vec::from(again.clone()));

    // inside other things
    let mut till = Till { name: String::from("north"), waiting: VecDeque::new() };
    till.waiting.extend([7, 8, 9]);
    let copy = till.clone();
    println!("{:?} {:?}", serve(&mut till), serve(&mut till));
    println!("{:?} {}", till, till == copy);
    println!("{:#?}", copy);
    println!("{:?}", Till::default());
    let mut nested: Vec<VecDeque<(u8, char)>> = vec![VecDeque::new(); 2];
    nested[1].push_back((1, 'x'));
    nested[0].push_front((2, 'y'));
    nested[0].push_front((3, 'z'));
    println!("{:?}", nested);
    let mut words: VecDeque<String> = VecDeque::new();
    words.push_back("mid".to_string());
    words.push_front(String::from("start"));
    words.push_back(format!("end{}", words.len()));
    words[1].push('!');
    println!("{:?} {}", words, words.iter().map(|w| w.len()).sum::<usize>());

    // what is left in one is dropped with it
    println!("parcels");
    let mut belt: VecDeque<Parcel> = VecDeque::new();
    belt.push_back(Parcel("b"));
    belt.push_back(Parcel("c"));
    belt.push_front(Parcel("a"));
    belt.push_back(Parcel("d"));
    let taken = belt.pop_front();
    println!("  took {}", taken.as_ref().map(|p| p.0).unwrap_or("nothing"));
    drop(taken);
    belt.truncate(2);
    println!("  truncated to {}", belt.len());
    belt.pop_back();
    println!("  popped, {} left", belt.len());
}
