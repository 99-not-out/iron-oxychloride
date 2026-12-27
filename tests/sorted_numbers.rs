// Sorting numbers and looking for them in what is sorted: integers small and
// large, of either sign, in a Vec, in a part of one and in an array; and the
// same for what is not a number, which goes the long way round.

fn scattered(count: usize, seed: u64) -> Vec<u64> {
    let mut state = seed;
    let mut numbers = Vec::new();
    for _ in 0..count {
        state = state.wrapping_mul(0x5851_F42D_4C95_7F2D).wrapping_add(0x1405_7B7E_F767_814F);
        numbers.push(state >> 11);
    }
    numbers
}

fn in_order<T: PartialOrd>(items: &[T]) -> bool {
    items.windows(2).all(|pair| pair[0] <= pair[1])
}

fn found(looked: Result<usize, usize>) -> String {
    let (word, at) = match looked {
        Ok(at) => ("at", at),
        Err(at) => ("before", at),
    };
    format!("{} {}", word, at)
}

fn main() {
    // small ones, of both signs, with some that come twice
    let mut tides: Vec<i32> = scattered(3000, 11).iter().map(|n| (*n % 2001) as i32 - 1000).collect();
    let sum_before: i64 = tides.iter().map(|n| *n as i64).sum();
    tides.sort();
    let sum_after: i64 = tides.iter().map(|n| *n as i64).sum();
    println!("{} {} {}", in_order(&tides), sum_before == sum_after, tides.len());
    println!("{:?} {:?}", &tides[..5], &tides[2995..]);
    println!("{} {}", found(tides.binary_search(&-1000)), found(tides.binary_search(&1000)));
    println!("{} {}", found(tides.binary_search(&-1001)), found(tides.binary_search(&1001)));
    tides.dedup();
    println!("{} {:?} {:?}", tides.len(), tides.first(), tides.last());
    let mut missing = 0;
    for wanted in -1000..=1000 {
        match tides.binary_search(&wanted) {
            Ok(at) => assert_eq!(tides[at], wanted),
            Err(at) => {
                assert!(at == tides.len() || tides[at] > wanted);
                assert!(at == 0 || tides[at - 1] < wanted);
                missing += 1;
            }
        }
    }
    println!("{} {}", missing, missing + tides.len());

    // of several that are alike, which one is found
    let mut alike = Vec::new();
    for length in 1..=17 {
        let same = vec![7u8; length];
        alike.push(same.binary_search(&7).unwrap());
    }
    println!("{:?}", alike);
    let runs = [1, 1, 1, 2, 2, 2, 2, 3, 3, 5, 5, 5, 5, 5, 8];
    let hits: Vec<String> = (0..=9).map(|wanted| found(runs.binary_search(&wanted))).collect();
    println!("{}", hits.join(", "));
    let twins = vec!["ebb", "ebb", "ebb", "flood", "flood", "slack", "slack", "slack", "slack"];
    println!("{} {} {}", found(twins.binary_search(&"ebb")), found(twins.binary_search(&"flood")),
             found(twins.binary_search(&"slack")));

    // ones that fill the word, among ones that do not
    let mut wide: Vec<u64> = scattered(500, 5).iter().map(|n| n << 11).collect();
    wide.extend([0, 1, u64::MAX, u64::MAX - 1, 1 << 62, (1 << 62) - 1, 1 << 63]);
    wide.sort_unstable();
    println!("{} {} {} {}", in_order(&wide), wide[0], wide[1], wide[wide.len() - 1]);
    println!("{} {}", found(wide.binary_search(&(1 << 62))), found(wide.binary_search(&(1 << 63))));
    println!("{} {}", found(wide.binary_search(&u64::MAX)), found(wide.binary_search(&2)));
    let mut deep: Vec<i64> = vec![i64::MAX, -1, i64::MIN, 0, 1 << 62, -(1 << 62) - 1, 7, -7];
    deep.sort();
    println!("{:?}", deep);
    println!("{} {}", found(deep.binary_search(&i64::MIN)), found(deep.binary_search(&(i64::MIN + 1))));

    // a part of a Vec, and an array, and none at all
    let mut berths = vec![9, 8, 7, 6, 5, 4, 3, 2, 1, 0];
    berths[2..8].sort();
    println!("{:?}", berths);
    println!("{} {}", found(berths[2..8].binary_search(&5)), found(berths[2..8].binary_search(&9)));
    let mut knots = [31u8, 4, 15, 9, 26, 5, 35, 8];
    knots.sort();
    println!("{:?} {} {}", knots, found(knots.binary_search(&26)), found(knots.binary_search(&27)));
    // a part of an array: sorted, searched, and looked into by its own numbering
    let mut hauls = [50, 40, 9, 7, 5, 3, 30, 20];
    hauls[2..6].sort();
    let middle = &hauls[2..6];
    println!("{:?} {} {} {}", hauls, middle[0], middle[3], found(middle.binary_search(&7)));
    println!("{} {}", found(hauls[2..6].binary_search(&4)), found(hauls[3..].binary_search(&9)));
    let kept: Vec<i32> = middle.iter().rev().map(|haul| haul * 2).collect();
    println!("{:?}", kept);
    let mut none: Vec<u16> = Vec::new();
    none.sort();
    println!("{:?} {}", none, found(none.binary_search(&3)));
    let mut one = vec![-3i8];
    one.sort();
    println!("{:?} {} {}", one, found(one.binary_search(&-3)), found(one.binary_search(&4)));

    // and what is not an integer: floats by a comparison, words, pairs
    let mut swells = vec![2.5, -0.5, 1e300, -1e300, 0.0, 2.25];
    swells.sort_by(|a, b| a.partial_cmp(b).unwrap());
    println!("{:?}", swells);
    let mut ports = vec!["Whitby", "Amble", "Seaham", "amble", "Blyth"];
    ports.sort();
    println!("{:?} {} {}", ports, found(ports.binary_search(&"Blyth")), found(ports.binary_search(&"Craster")));
    let mut calls = vec![(3, "noon"), (1, "dusk"), (3, "dawn"), (1, "dawn"), (2, "noon")];
    calls.sort();
    println!("{:?} {}", calls, found(calls.binary_search(&(3, "dawn"))));
    calls.sort_by_key(|call| call.1.len());
    println!("{:?}", calls);
    let mut letters = vec!['q', 'B', 'z', 'a'];
    letters.sort();
    println!("{:?} {}", letters, found(letters.binary_search(&'q')));
}
