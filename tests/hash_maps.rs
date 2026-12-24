// HashMap: what is kept under a key, found again, changed and taken out.
// A map hands out its entries in no order a program can count on, so
// wherever more than one of them is printed, they are sorted first.

use std::collections::HashMap;

fn listed(map: &HashMap<String, u32>) -> Vec<(&str, u32)> {
    let mut entries: Vec<(&str, u32)> = map.iter().map(|(name, n)| (name.as_str(), *n)).collect();
    entries.sort();
    entries
}

fn main() {
    let mut berths: HashMap<String, u32> = HashMap::new();
    println!("{} {} {:?}", berths.len(), berths.is_empty(), berths);

    // insert gives back what the key held before
    println!("{:?}", berths.insert(String::from("Curlew"), 4));
    println!("{:?}", berths);
    println!("{:?}", berths.insert("Petrel".to_string(), 9));
    println!("{:?}", berths.insert(String::from("Curlew"), 6));
    println!("{} {}", berths.len(), berths.is_empty());
    println!("{:?}", listed(&berths));

    // looked up by a &String, or by a &str
    let name = String::from("Petrel");
    println!("{:?} {:?} {:?}", berths.get(&name), berths.get("Curlew"), berths.get("Gannet"));
    println!("{} {}", berths.contains_key("Petrel"), berths.contains_key("petrel"));
    println!("{:?}", berths.get_key_value("Curlew"));
    println!("{}", berths["Curlew"] + berths[&name]);

    // changed where it is
    if let Some(n) = berths.get_mut("Petrel") {
        *n += 10;
    }
    println!("{:?}", berths.get_mut("Gannet"));
    println!("{:?}", berths.get("Petrel"));
    for (boat, n) in berths.iter_mut() {
        if boat.starts_with('C') {
            *n *= 100;
        }
    }
    for n in berths.values_mut() {
        *n += 1;
    }
    println!("{:?}", listed(&berths));

    // keys and values on their own
    let mut names: Vec<&String> = berths.keys().collect();
    names.sort();
    let mut counts: Vec<u32> = berths.values().copied().collect();
    counts.sort();
    println!("{:?} {:?} {}", names, counts, berths.values().sum::<u32>());

    // taken out
    println!("{:?} {:?}", berths.remove("Curlew"), berths.remove("Curlew"));
    println!("{:?} {}", berths.remove_entry("Petrel"), berths.len());
    println!("{:?}", berths);

    // by reference, by mutable reference, and by value
    let mut holds: HashMap<char, Vec<u8>> = HashMap::new();
    holds.insert('a', vec![1, 2]);
    holds.insert('b', vec![]);
    holds.insert('c', vec![3]);
    let mut total = 0;
    for (deck, crates) in &holds {
        total += crates.len() + (*deck as usize - 'a' as usize);
    }
    println!("{}", total);
    for (_, crates) in &mut holds {
        crates.push(0);
    }
    let mut emptied: Vec<(char, Vec<u8>)> = Vec::new();
    for (deck, crates) in holds {
        emptied.push((deck, crates));
    }
    emptied.sort();
    println!("{:?}", emptied);

    // one map from another, and from pairs
    let pairs = vec![("lead", 11.34), ("tin", 7.31), ("zinc", 7.14)];
    let density: HashMap<&str, f64> = pairs.into_iter().collect();
    println!("{} {:?} {:?}", density.len(), density.get("tin"), density.get(&"brass"));
    let heavier: HashMap<&str, f64> = density.iter().filter(|(_, d)| **d > 7.2).map(|(m, d)| (*m, *d)).collect();
    let mut metals: Vec<_> = heavier.keys().collect();
    metals.sort();
    println!("{:?}", metals);
    let squares = HashMap::from([(2, 4), (3, 9)]);
    println!("{:?} {:?} {}", squares.get(&3), squares.get(&4), squares[&2]);

    // the same map twice over
    let mut copy = squares.clone();
    println!("{}", copy == squares);
    copy.insert(4, 16);
    println!("{} {} {}", copy == squares, copy != squares, squares.len());
    let mut other = HashMap::new();
    other.insert(3, 9);
    other.insert(2, 4);
    println!("{}", other == squares);

    // more of them at once, and fewer
    let mut stock: HashMap<String, i32> = HashMap::new();
    stock.extend(vec![(String::from("rope"), 40), (String::from("tar"), 3)]);
    stock.extend([(String::from("tar"), 5), (String::from("nails"), 900)]);
    let mut all: Vec<_> = stock.iter().collect();
    all.sort();
    println!("{:?}", all);
    stock.retain(|item, n| *n > 4 && item != "nails");
    let mut left: Vec<_> = stock.into_iter().collect();
    left.sort();
    println!("{:?}", left);

    let mut tally: HashMap<bool, usize> = HashMap::with_capacity(2);
    tally.insert(true, 1);
    tally.clear();
    println!("{} {:?}", tally.len(), tally);

    let one: HashMap<&str, (i32, i32)> = HashMap::from([("origin", (0, 0))]);
    println!("{:?}", one);
    println!("{:#?}", one);
    let none: HashMap<u8, u8> = HashMap::new();
    println!("{:#?}", none);
}
