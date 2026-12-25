// A closure borrows the variables of the code around it that its body
// names, where it is written: to read them, or to write to them, as the
// body does. They are lent for as long as the closure may still be called,
// and what it took by value is gone into it.

use std::collections::HashMap;

struct Orchard {
    rows: Vec<u32>,
    picked: HashMap<u32, u32>,
    yield_per_tree: u32,
}

impl Orchard {
    fn weigh(&self, row: u32) -> u32 {
        row * self.yield_per_tree
    }

    fn tallied(&mut self, row: u32) -> u32 {
        *self.picked.entry(row).or_insert_with(|| self.weigh(row))
    }
}

fn read_while_it_counts() {
    let mut apples = 0;
    let mut pick = || apples += 1;
    println!("{}", apples);
    pick();
}

fn changed_while_it_looks() {
    let mut crates = vec![4];
    let look = || println!("{:?}", crates);
    crates.push(6);
    look();
}

fn two_that_fill() {
    let mut crates = vec![4];
    let mut fill = || crates.push(1);
    let mut top_up = || crates.push(2);
    fill();
    top_up();
}

fn set_while_it_counts() {
    let mut apples = 0;
    let mut pick = || apples += 1;
    apples = 12;
    pick();
}

fn given_away_while_it_looks() {
    let crates = vec![4];
    let look = || println!("{:?}", crates);
    drop(crates);
    look();
}

fn filled_while_one_is_read() {
    let mut crates = vec![4];
    let first = &crates[0];
    let mut fill = || crates.push(1);
    fill();
    println!("{}", first);
}

fn looked_at_while_one_is_set() {
    let mut crates = vec![4];
    let first = &mut crates[0];
    let look = || println!("{:?}", crates);
    look();
    *first = 9;
}

fn one_side_and_the_same_side() {
    let mut cart = (3, 5);
    let mut load = || cart.0 += 1;
    let other = &cart.1;
    let same = &cart.0;
    load();
    println!("{} {}", other, same);
}

fn kept_by_what_it_took() {
    let label = String::from("russet");
    let name = &label;
    let length = move || name.len();
    drop(label);
    println!("{}", length());
}

fn filled_as_it_is_gone_over() {
    let mut crates = vec![4, 2];
    crates.iter().for_each(|c| crates.push(*c));
}

fn sifted_by_its_own_length() {
    let mut crates = vec![4, 2];
    crates.retain(|c| *c as usize > crates.len());
}

fn kept_in_what_is_to_come() {
    let mut weight = 0;
    let crates = vec![4, 2];
    let weighed = crates.iter().map(|c| {
        weight += c;
        c
    });
    println!("{}", weight);
    for _ in weighed {}
}

fn one_inside_another() {
    let mut crates = vec![4];
    let mut outer = || {
        let mut inner = || crates.push(2);
        inner();
    };
    crates.push(3);
    outer();
}

fn counted_and_then_set() {
    let mut apples = 1;
    let more = || apples + 1;
    apples += 1;
    println!("{} {}", more(), apples);
}

fn one_of_a_row() {
    let mut trees = [1, 2, 3];
    let mut graft = || trees[0] += 1;
    let last = &trees[2];
    graft();
    println!("{}", last);
}

fn in_a_box() {
    let mut cart = Box::new((3, 5));
    let mut load = || cart.0 += 1;
    let other = &cart.1;
    let same = &cart.0;
    load();
    println!("{} {}", other, same);
}

fn eaten_while_one_is_read() {
    let crates = vec![4];
    let first = &crates[0];
    let eat = || drop(crates);
    println!("{}", first);
    eat();
}

fn taken_while_it_is_read() {
    let crates = vec![4];
    let all = &crates;
    let take = move || crates.len();
    println!("{} {}", all.len(), take());
}

fn all_of_it_after_all() {
    let mut cart = (vec![3], vec![5]);
    let mut load = || {
        let n = cart.1.len();
        cart.0.push(n as u32);
        println!("{:?}", cart);
    };
    let other = &cart.1;
    load();
    println!("{:?}", other);
}

fn copied_while_it_counts() {
    let mut apples = 0;
    let mut pick = || {
        apples += 1;
        apples
    };
    let first = pick();
    let seen = apples;
    let second = pick();
    println!("{} {} {}", first, seen, second);
}

fn copied_into_it_while_set() {
    let mut apples = 1;
    let set = &mut apples;
    let more = move || apples + 1;
    *set = 3;
    println!("{}", more());
}

fn one_for_each_turn() {
    let mut crates = vec![4];
    let mut fillers: Vec<Box<dyn FnMut()>> = Vec::new();
    for _ in 0..2 {
        fillers.push(Box::new(|| crates.push(1)));
    }
    println!("{}", fillers.len());
}

fn read_between_two_calls() {
    let mut label = String::from("cox");
    let mut add = |c: char| label.push(c);
    add('e');
    let length = label.len();
    add('s');
    println!("{}", length);
}

fn changed_between_two_calls() {
    let mut label = String::from("cox");
    let length = || label.len();
    let before = length();
    label.push('e');
    let after = length();
    println!("{} {}", before, after);
}

fn filled_by_what_goes_over_it() {
    let mut labels = vec![String::from("cox")];
    let lengths: Vec<usize> = labels
        .iter()
        .map(|l| {
            labels.push(l.clone());
            l.len()
        })
        .collect();
    println!("{:?}", lengths);
}

fn cleared_while_it_tallies() {
    let mut tally: HashMap<String, u32> = HashMap::new();
    let row = String::from("north");
    let mut note = |by: u32| *tally.entry(row.clone()).or_insert(0) += by;
    tally.clear();
    note(1);
}

fn main() {
    let mut orchard = Orchard { rows: vec![1, 2], picked: HashMap::new(), yield_per_tree: 40 };
    println!("{} {}", orchard.tallied(1), orchard.rows.len());
    read_while_it_counts();
    changed_while_it_looks();
    two_that_fill();
    set_while_it_counts();
    given_away_while_it_looks();
    filled_while_one_is_read();
    looked_at_while_one_is_set();
    one_side_and_the_same_side();
    kept_by_what_it_took();
    filled_as_it_is_gone_over();
    sifted_by_its_own_length();
    kept_in_what_is_to_come();
    one_inside_another();
    counted_and_then_set();
    one_of_a_row();
    in_a_box();
    eaten_while_one_is_read();
    taken_while_it_is_read();
    all_of_it_after_all();
    copied_while_it_counts();
    copied_into_it_while_set();
    one_for_each_turn();
    read_between_two_calls();
    changed_between_two_calls();
    filled_by_what_goes_over_it();
    cleared_while_it_tallies();
}
