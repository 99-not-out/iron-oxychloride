// `Reverse(x)` is `x` with its order turned round: the greater is the lesser.

use std::cmp::Reverse;
use std::collections::{BTreeMap, BTreeSet, HashSet};

#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord)]
struct Lot {
    bid: Reverse<u32>,
    number: u8,
}

fn main() {
    let low = Reverse(3);
    let high = Reverse(8);
    println!("{} {} {} {}", low < high, low > high, low == high, low >= Reverse(3));
    println!("{:?} {:?}", low.cmp(&high), high.partial_cmp(&low));
    println!("{:?} {:?} {}", low, Reverse("spar"), low.0 + high.0);
    println!("{:?} {:?}", low.max(high), std::cmp::min(low, high));
    let Reverse(inside) = high;
    let copy = low;
    println!("{} {:?} {:?}", inside, copy, low.clone());

    let mut depths = vec![14, 3, 27, 9];
    depths.sort_by_key(|depth| Reverse(*depth));
    println!("{:?}", depths);
    let mut names = vec!["mizzen", "fore", "main"];
    names.sort_by_key(|name| Reverse(name.len()));
    println!("{:?}", names);
    let mut finishers = vec![("Petrel", 31), ("Gannet", 44), ("Fulmar", 31), ("Skua", 52)];
    finishers.sort_by_key(|&(name, points)| (Reverse(points), name));
    println!("{:?}", finishers);
    println!("{:?}", depths.iter().map(|depth| std::cmp::Reverse(*depth)).max());
    println!("{:?}", depths.iter().copied().map(Reverse).min());
    println!("{:?}", depths.iter().min_by_key(|depth| Reverse(**depth)));

    let falling: BTreeSet<Reverse<u8>> = [4, 9, 1, 6].into_iter().map(Reverse).collect();
    println!("{:?}", falling);
    println!("{:?} {:?}", falling.first(), falling.iter().map(|r| r.0).collect::<Vec<_>>());
    let mut ledger: BTreeMap<Reverse<String>, u32> = BTreeMap::new();
    ledger.insert(Reverse(String::from("anchor")), 2);
    ledger.insert(Reverse(String::from("windlass")), 1);
    ledger.insert(Reverse(String::from("capstan")), 5);
    println!("{:?}", ledger);
    println!("{:?}", ledger.get(&Reverse(String::from("capstan"))));
    let seen: HashSet<Reverse<u8>> = HashSet::from([Reverse(2), Reverse(2), Reverse(5)]);
    println!("{} {}", seen.len(), seen.contains(&Reverse(5)));

    let twice = Reverse(Reverse(4));
    println!("{} {:?}", twice < Reverse(Reverse(6)), twice);
    println!("{} {}", Some(Reverse(1)) < Some(Reverse(2)), (Reverse(1), 5) < (Reverse(1), 6));
    println!("{:?} {:?}", Reverse::<u8>::default(), Reverse(vec![1, 2]) < Reverse(vec![1]));
    let mut wrapped = Reverse(String::from("lee"));
    wrapped.0.push_str("ward");
    println!("{:?} {}", wrapped, wrapped.0.len());

    let mut lots = vec![
        Lot { bid: Reverse(40), number: 2 },
        Lot { bid: Reverse(75), number: 1 },
        Lot { bid: Reverse(40), number: 1 },
    ];
    lots.sort();
    println!("{:?}", lots);
    println!("{:?}", lots.iter().max().map(|lot| lot.number));
}
