// The order of a Result: every Ok comes before every Err, and two of a kind
// are in the order of what they hold. So it is wherever one is compared: by
// an operator, by `cmp`, by a sort, as a key, and inside another type.

use std::cmp::Ordering;
use std::collections::{BTreeMap, BTreeSet, BinaryHeap};

fn gauge(reading: i32) -> Result<i32, i32> {
    if reading >= 0 { Ok(reading) } else { Err(reading) }
}

fn main() {
    let fair: Result<i32, i32> = Ok(7);
    let foul: Result<i32, i32> = Err(2);
    println!("{} {} {} {}", fair < foul, fair > foul, fair <= foul, fair >= foul);
    println!("{} {}", fair == foul, fair != foul);
    println!("{:?} {:?}", fair.cmp(&foul), foul.cmp(&fair));
    println!("{:?} {:?}", fair.partial_cmp(&foul), foul.partial_cmp(&foul));
    println!("{:?} {:?}", fair.max(foul), fair.min(foul));

    let mut readings: Vec<Result<i32, i32>> = [4, -9, 0, -1, 12].iter().map(|r| gauge(*r)).collect();
    readings.sort();
    println!("{:?}", readings);
    println!("{:?} {:?}", readings.iter().max(), readings.iter().min());
    println!("{:?} {:?}", readings.binary_search(&gauge(-1)), readings.binary_search(&gauge(5)));
    readings.sort_by(|a, b| b.cmp(a));
    println!("{:?}", readings);

    // inside a tuple, a Vec and an Option
    println!("{}", (gauge(9), 1) < (gauge(-9), 1));
    println!("{}", vec![gauge(1), gauge(-5)] < vec![gauge(1), gauge(3)]);
    println!("{} {}", Some(gauge(-3)) > Some(gauge(30)), None < Some(gauge(-3)));
    println!("{:?}", [gauge(-2), gauge(2)].iter().max());

    // as what a collection keeps in order
    let set: BTreeSet<Result<u8, char>> = [Err('q'), Ok(3), Err('b'), Ok(1)].into_iter().collect();
    println!("{:?}", set);
    let mut by_result: BTreeMap<Result<&str, &str>, usize> = BTreeMap::new();
    for (place, word) in ["tern", "gull", "skua"].iter().enumerate() {
        by_result.insert(if place == 1 { Err(*word) } else { Ok(*word) }, place);
    }
    println!("{:?}", by_result);
    let mut heap = BinaryHeap::new();
    for r in [3, -4, 8, -1] { heap.push(gauge(r)); }
    println!("{:?} {:?}", heap.pop(), heap.pop());

    // what is held may be only partly ordered
    let adrift: Result<f64, f64> = Ok(f64::NAN);
    println!("{:?} {:?}", adrift.partial_cmp(&Ok(1.0)), adrift.partial_cmp(&Err(1.0)));
    println!("{}", Ok::<f64, f64>(2.5) < Err(0.5));

    // and an Option beside it: None before every Some
    let mut berths = vec![Some(gauge(5)), None, Some(gauge(-5)), Some(gauge(1))];
    berths.sort();
    println!("{:?}", berths);
    println!("{}", matches!(gauge(1).cmp(&gauge(-1)), Ordering::Less));
}
