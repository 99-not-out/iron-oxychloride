// `into_iter` is asked of the reference where the receiver is one: of a
// `&Vec<T>` or a `&[T]` it gives `&T`, of a `&mut Vec<T>` it gives `&mut T`,
// and only of the collection itself does it give what the collection held.

use std::collections::{BTreeMap, BTreeSet, HashMap, VecDeque};

#[derive(Debug, Clone, PartialEq)]
struct Crate {
    label: String,
    kilos: u32,
}

fn crates() -> Vec<Crate> {
    vec![
        Crate { label: String::from("pears"), kilos: 12 },
        Crate { label: String::from("quinces"), kilos: 7 },
        Crate { label: String::from("medlars"), kilos: 3 },
    ]
}

fn twice(row: &[i32]) -> i32 {
    row.into_iter().map(|n| *n * 2).sum()
}

fn widest(names: &Vec<String>) -> usize {
    names.into_iter().map(|name| name.len()).max().unwrap_or(0)
}

fn load(hold: &Vec<Crate>) -> u32 {
    let mut total = 0;
    for one in hold.into_iter() {
        total += one.kilos;
    }
    total
}

fn raise(row: &mut Vec<i32>) {
    for n in row.into_iter() {
        *n += 100;
    }
}

fn tenfold(row: &mut [i32]) {
    row.into_iter().for_each(|n| *n *= 10);
}

fn reweigh(hold: &mut Vec<Crate>, by: u32) {
    for one in hold.into_iter() {
        one.kilos += by;
        one.label.push('!');
    }
}

fn bytes(code: &[u8; 4]) -> u32 {
    code.into_iter().map(|b| *b as u32).sum()
}

fn nudge(code: &mut [u8; 4]) {
    for b in code.into_iter() {
        *b += 1;
    }
}

fn evens<'a>(row: &'a [i32]) -> Vec<&'a i32> {
    row.into_iter().filter(|n| **n % 2 == 0).collect()
}

fn main() {
    // shared: the things are lent, and the collection is whole afterwards
    let row = vec![4, 9, 16];
    println!("{} {}", twice(&row), twice(&row[1..]));
    let lent = &row;
    let first_two: Vec<&i32> = lent.into_iter().take(2).collect();
    println!("{:?}", first_two);
    let copies: Vec<i32> = (&row).into_iter().copied().collect();
    let total: i32 = (&row).into_iter().sum();
    println!("{:?} {} {:?}", copies, total, row);
    let deep = &&row;
    println!("{:?}", deep.into_iter().map(|n| *n + 1).collect::<Vec<i32>>());
    println!("{:?}", evens(&row));
    println!("{:?}", lent.into_iter().rev().enumerate().map(|(i, n)| i as i32 * *n).collect::<Vec<_>>());
    println!("{:?}", lent.into_iter().zip(row.iter()).filter(|(a, b)| a == b).count());
    println!("{:?}", lent.into_iter().position(|&n| n == 9));
    println!("{:?}", lent.into_iter().max());
    println!("{:?}", lent.into_iter().cloned().fold(0, |sum, n| sum + n));

    let names = vec![String::from("fig"), String::from("damson"), String::from("sloe")];
    println!("{}", widest(&names));
    let shouted: Vec<String> = (&names).into_iter().map(|name| name.to_uppercase()).collect();
    println!("{:?} {:?}", shouted, names);
    let hold = crates();
    println!("{} {}", load(&hold), hold.len());
    let heavy: Vec<&Crate> = (&hold).into_iter().filter(|one| one.kilos > 5).collect();
    println!("{:?}", heavy.into_iter().map(|one| one.label.as_str()).collect::<Vec<_>>());

    // mutable: the things are lent to be changed, where they are
    let mut counts = vec![1, 2, 3];
    raise(&mut counts);
    tenfold(&mut counts);
    tenfold(&mut counts[2..]);
    println!("{:?}", counts);
    let through = &mut counts;
    for n in through.into_iter() {
        *n -= 10;
    }
    through.push(0);
    let had = through.into_iter().count();
    through.push(had as i32);
    println!("{:?}", counts);
    (&mut counts).into_iter().skip(3).for_each(|n| *n = -*n);
    println!("{:?}", counts);
    let mut hold = crates();
    reweigh(&mut hold, 5);
    println!("{:?}", hold);
    for (place, one) in (&mut hold).into_iter().enumerate() {
        one.kilos = place as u32;
    }
    println!("{:?}", hold.iter().map(|one| one.kilos).collect::<Vec<_>>());

    // arrays
    let mut code = [1u8, 2, 3, 4];
    println!("{}", bytes(&code));
    nudge(&mut code);
    nudge(&mut code);
    println!("{:?} {}", code, bytes(&code));
    let pairs = [(1, 'a'), (2, 'b')];
    let letters: String = (&pairs).into_iter().map(|pair| pair.1).collect();
    println!("{} {:?}", letters, pairs);

    // the collection itself: what it held is given away
    let owned: Vec<String> = names.into_iter().map(|mut name| { name.push('s'); name }).collect();
    println!("{:?}", owned);
    let kilos: u32 = hold.into_iter().map(|one| one.kilos).sum();
    println!("{}", kilos);
    let squares: Vec<i32> = [1, 2, 3].into_iter().map(|n| n * n).collect();
    println!("{:?}", squares);

    // the other collections
    let mut stock = BTreeMap::new();
    stock.insert("plum", 3);
    stock.insert("bullace", 8);
    let seen = &stock;
    for (name, count) in seen.into_iter() {
        println!("{} {}", *name, *count + 1);
    }
    for (_, count) in (&mut stock).into_iter() {
        *count *= 2;
    }
    println!("{:?}", stock);
    let mut tally: HashMap<char, u32> = HashMap::new();
    tally.insert('x', 1);
    let counted = &mut tally;
    for (_, n) in counted.into_iter() {
        *n += 41;
    }
    counted.insert('y', 0);
    println!("{:?} {}", tally.get(&'x'), tally.len());
    let mut kinds = BTreeSet::new();
    kinds.insert(30);
    kinds.insert(12);
    let known = &kinds;
    println!("{}", known.into_iter().map(|k| *k).sum::<i32>());
    let mut queue = VecDeque::new();
    queue.push_back(5);
    queue.push_back(6);
    let waiting = &queue;
    println!("{:?}", waiting.into_iter().map(|n| *n * 2).collect::<Vec<i32>>());
    for n in (&mut queue).into_iter() {
        *n += 1;
    }
    println!("{:?} {:?} {}", queue, kinds, stock.len());
}
