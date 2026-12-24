// HashSet: what is in, and what is not. As with a map, the order in which a
// set gives up its elements is nobody's to count on: they are sorted here
// before more than one is printed.

use std::collections::HashSet;

fn in_order<T: Ord + Clone>(set: &HashSet<T>) -> Vec<T> {
    let mut items: Vec<T> = set.iter().cloned().collect();
    items.sort();
    items
}

fn main() {
    let mut flags: HashSet<&str> = HashSet::new();
    println!("{} {} {:?}", flags.len(), flags.is_empty(), flags);

    // insert says whether it was new
    println!("{} {} {}", flags.insert("quarantine"), flags.insert("pilot"), flags.insert("quarantine"));
    println!("{} {}", flags.len(), flags.is_empty());
    println!("{} {}", flags.contains("pilot"), flags.contains("diver"));
    println!("{:?}", in_order(&flags));

    // and remove whether it was there
    println!("{} {}", flags.remove("pilot"), flags.remove("pilot"));
    println!("{:?} {:#?}", flags, flags);
    println!("{:?} {:?}", flags.get("quarantine"), flags.get("pilot"));
    println!("{:?} {:?} {}", flags.take("quarantine"), flags.take("quarantine"), flags.len());

    // from what there is: each thing once
    let digits: HashSet<u32> = [3, 1, 4, 1, 5, 9, 2, 6, 5, 3].into_iter().collect();
    println!("{} {:?}", digits.len(), in_order(&digits));
    let letters: HashSet<char> = "mississippi".chars().collect();
    println!("{:?}", in_order(&letters));
    let small = HashSet::from([2, 3, 5, 7]);
    let odd: HashSet<u32> = (1..10).filter(|n| n % 2 == 1).collect();

    // two sets, taken together and apart
    let mut both: Vec<&u32> = small.union(&odd).collect();
    both.sort();
    println!("{:?}", both);
    let mut shared: Vec<u32> = small.intersection(&odd).copied().collect();
    shared.sort();
    println!("{:?}", shared);
    let mut only_small: Vec<_> = small.difference(&odd).collect();
    only_small.sort();
    let mut only_odd: Vec<_> = odd.difference(&small).collect();
    only_odd.sort();
    println!("{:?} {:?}", only_small, only_odd);
    let mut one_side: Vec<_> = small.symmetric_difference(&odd).copied().collect();
    one_side.sort();
    println!("{:?}", one_side);

    // the same four as operators, which make new sets
    let either = &small | &odd;
    let in_both = &small & &odd;
    let even_prime = &small - &odd;
    let in_one = &small ^ &odd;
    println!("{:?} {:?}", in_order(&either), in_order(&in_both));
    println!("{:?} {:?}", in_order(&even_prime), in_order(&in_one));
    println!("{} {}", in_order(&(&(&small | &odd) - &in_one)) == in_order(&in_both), small.len() + odd.len());

    let few = HashSet::from([3, 7]);
    println!("{} {} {}", few.is_subset(&small), small.is_subset(&few), small.is_subset(&small));
    println!("{} {} {}", small.is_superset(&few), few.is_superset(&small), few.is_superset(&few));
    println!("{} {}", few.is_disjoint(&small), few.is_disjoint(&HashSet::from([4, 8])));

    // the same elements make the same set, however they went in
    let mut again = HashSet::new();
    for n in [7, 5, 3, 2, 2] {
        again.insert(n);
    }
    println!("{} {}", again == small, again == few);
    let mut copy = small.clone();
    copy.remove(&2);
    println!("{} {} {}", copy != small, copy.len(), small.len());

    // more at once, fewer at once
    let mut crew: HashSet<String> = HashSet::with_capacity(8);
    crew.extend(vec![String::from("bosun"), String::from("cook")]);
    crew.extend(["mate", "cook", "purser"].iter().map(|s| s.to_string()));
    println!("{:?}", in_order(&crew));
    println!("{} {}", crew.contains("mate"), crew.contains(&String::from("gunner")));
    crew.retain(|who| who.len() > 4);
    println!("{:?}", in_order(&crew));
    println!("{:?} {:?}", crew.replace(String::from("bosun")), crew.replace(String::from("gunner")));

    // by reference, and by value
    let mut longest = 0;
    for who in &crew {
        longest = longest.max(who.len());
    }
    println!("{}", longest);
    let mut gone: Vec<String> = Vec::new();
    for who in crew {
        gone.push(who);
    }
    gone.sort();
    println!("{:?}", gone);

    let mut marks: HashSet<(i32, i32)> = HashSet::from([(0, 0), (4, -2)]);
    println!("{} {}", marks.contains(&(4, -2)), marks.contains(&(-2, 4)));
    let mut taken: Vec<(i32, i32)> = marks.drain().collect();
    taken.sort();
    println!("{:?} {}", taken, marks.len());
    marks.insert((1, 1));
    marks.clear();
    println!("{:?}", marks);

    let lone: HashSet<Option<bool>> = HashSet::from([Some(true)]);
    println!("{:?}", lone);
    println!("{:#?}", lone);
}
