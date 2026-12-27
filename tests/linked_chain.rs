// LinkedList: things in a row, reached from either end.

use std::collections::LinkedList;

#[derive(Debug, Clone, PartialEq, PartialOrd, Default)]
struct Train {
    cars: LinkedList<String>,
}

struct Lamp(u8);

impl Drop for Lamp {
    fn drop(&mut self) {
        println!("  lamp {} out", self.0);
    }
}

fn longest(cars: &LinkedList<String>) -> Option<&String> {
    cars.iter().max_by_key(|car| car.len())
}

fn main() {
    let mut chain: LinkedList<u32> = LinkedList::new();
    println!("{:?} {} {}", chain, chain.len(), chain.is_empty());
    chain.push_back(20);
    chain.push_back(30);
    chain.push_front(10);
    println!("{:?} {} {}", chain, chain.len(), chain.is_empty());
    println!("{:?} {:?} {} {}", chain.front(), chain.back(), chain.contains(&30), chain.contains(&31));
    if let Some(head) = chain.front_mut() {
        *head += 1;
    }
    if let Some(tail) = chain.back_mut() {
        *tail -= 1;
    }
    println!("{:?}", chain);
    println!("{:?} {:?} {:?}", chain.pop_front(), chain.pop_back(), chain);
    println!("{:?} {:?} {:?}", chain.pop_back(), chain.pop_back(), chain.pop_front());

    let mut odds = LinkedList::from([1, 3, 5]);
    let mut evens: LinkedList<i32> = (1..4).map(|n| n * 2).collect();
    for n in &odds {
        print!("{} ", n);
    }
    println!();
    for n in &mut evens {
        *n = -*n;
    }
    for n in odds.iter_mut() {
        *n *= 10;
    }
    println!("{:?} {:?}", odds, evens);
    odds.append(&mut evens);
    println!("{:?} {:?} {}", odds, evens, evens.is_empty());
    let rest = odds.split_off(4);
    println!("{:?} {:?}", odds, rest);
    odds.extend(rest.iter().map(|n| n * 100));
    odds.extend(vec![7, 8]);
    println!("{:?}", odds);
    println!("{:?}", odds.iter().rev().take(3).collect::<Vec<_>>());
    println!("{} {:?}", odds.iter().sum::<i32>(), odds.iter().position(|&n| n == -2));
    let mut total = 0;
    for n in odds.clone() {
        total += n;
    }
    let as_vec: Vec<i32> = odds.into_iter().filter(|n| n % 20 == 0).collect();
    println!("{} {:?}", total, as_vec);

    let a = LinkedList::from(["x", "y"]);
    let mut b = a.clone();
    println!("{} {} {}", a == b, a != b, a < b);
    b.push_back("z");
    println!("{} {} {}", a == b, a < b, a > b);
    b.clear();
    println!("{:?} {} {}", b, b.len(), b == LinkedList::new());

    let mut train = Train::default();
    println!("{:?}", train);
    train.cars.push_back(String::from("coal"));
    train.cars.push_back(String::from("passengers"));
    train.cars.push_front(String::from("engine"));
    println!("{:?} {:?}", train, longest(&train.cars));
    println!("{:#?}", train);
    let shorter = Train { cars: train.cars.iter().take(2).cloned().collect() };
    println!("{} {}", shorter == train, shorter < train);
    if let Some(car) = train.cars.back_mut() {
        car.push_str(" (full)");
    }
    println!("{:?}", train.cars.back());
    let nested: LinkedList<LinkedList<u8>> = LinkedList::from([LinkedList::from([1, 2]), LinkedList::new()]);
    println!("{:?} {}", nested, nested.iter().map(|inner| inner.len()).sum::<usize>());

    println!("lamps");
    let mut row = LinkedList::new();
    row.push_back(Lamp(2));
    row.push_front(Lamp(1));
    row.push_back(Lamp(3));
    let first = row.pop_front();
    println!("  took {}", first.map(|lamp| lamp.0).unwrap_or(0));
    let back = row.split_off(1);
    println!("  split: {} and {}", row.len(), back.len());
    drop(row);
    println!("  end");
}
