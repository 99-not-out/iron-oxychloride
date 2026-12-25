// An arm of a `match` can ask something before it takes what it matched: an
// `if` and a condition, after the pattern. What the pattern binds is only
// lent to the condition, and is taken once the condition has held; where it
// does not hold, the arms that follow are tried with the value as it was.
// But what the condition itself gave away is gone for them, whether it held
// or not. Every function here is refused once; moved_in_guards.expected says
// where, and with what words.

struct Sack {
    grain: String,
    weight: u32,
}

enum Load {
    Loose(String),
    Nothing,
}

fn grind(grain: String) -> usize {
    grain.len()
}

fn heft(grain: &String) -> usize {
    grain.len()
}

fn sacks() -> (String, String) {
    (String::from("rye"), String::from("spelt"))
}

fn tally() -> (String, u32) {
    (String::from("bushels"), 12)
}

// what the condition gives away

fn gone_in_the_asking_and_wanted_by_the_next_arm(bins: Option<usize>) -> usize {
    let grain = String::from("oats");
    match bins {
        Some(n) if grind(grain) > n => 1,
        _ => heft(&grain),
    }
}

fn gone_in_the_asking_and_wanted_two_arms_on(bins: Option<usize>) -> usize {
    let grain = String::from("barley");
    match bins {
        Some(n) if grind(grain) > n => 1,
        Some(_) => 2,
        None => heft(&grain),
    }
}

fn gone_late_in_the_asking_and_wanted_by_the_next_arm(bins: Option<usize>, dry: bool) -> usize {
    let grain = String::from("wheat");
    match bins {
        Some(n) if dry && grind(grain) > n => 1,
        _ => heft(&grain),
    }
}

fn gone_in_the_asking_and_wanted_by_its_own_arm(bins: Option<usize>) -> usize {
    let grain = String::from("maize");
    match bins {
        Some(n) if grind(grain) > n => heft(&grain),
        _ => 0,
    }
}

fn gone_in_the_asking_and_wanted_afterwards(bins: Option<usize>) -> usize {
    let grain = String::from("millet");
    let ground = match bins {
        Some(n) if grind(grain) > n => 1,
        _ => 0,
    };
    ground + heft(&grain)
}

fn gone_in_one_asking_and_wanted_in_the_next(bins: Option<usize>) -> usize {
    let grain = String::from("emmer");
    match bins {
        Some(n) if grind(grain) > n => 1,
        Some(n) if heft(&grain) > n => 2,
        _ => 0,
    }
}

fn gone_in_one_asking_and_again_in_the_next(bins: Option<usize>) -> usize {
    let grain = String::from("einkorn");
    match bins {
        Some(n) if grind(grain) > n => 1,
        Some(n) if grind(grain) > n + 1 => 2,
        _ => 0,
    }
}

// (the asking never says yes: but it has given the grain away by the time
// it says no)
fn gone_in_an_asking_that_never_holds(bins: Option<usize>) -> usize {
    let grain = String::from("groats");
    if matches!(bins, Some(n) if grind(grain) > n && (return 0)) {
        return 1;
    }
    heft(&grain)
}

fn gone_in_the_asking_of_a_matches(bins: Option<usize>) -> usize {
    let grain = String::from("flour");
    if matches!(bins, Some(n) if grind(grain) > n) {
        return 1;
    }
    heft(&grain)
}

// what the condition sets

fn set_in_the_asking_and_wanted_by_the_next_arm(bins: Option<usize>) -> usize {
    let grain;
    match bins {
        Some(n) if {
            grain = String::from("bran");
            n > 1
        } => 1,
        _ => heft(&grain),
    }
}

fn set_in_the_asking_and_wanted_afterwards(bins: Option<usize>) -> usize {
    let grain;
    match bins {
        Some(n) if {
            grain = String::from("chaff");
            n > 1
        } => {}
        _ => {}
    }
    heft(&grain)
}

fn set_in_the_asking_of_a_matches_and_wanted_afterwards(bins: Option<usize>) -> usize {
    let grain;
    if matches!(bins, Some(n) if {
        grain = String::from("husks");
        n > 1
    }) {
        return 1;
    }
    heft(&grain)
}

// what the pattern binds: lent to the condition, and taken when it has held

fn bound_by_an_arm_that_asks_after_it_went(dry: bool) -> usize {
    let pair = sacks();
    grind(pair.0);
    match pair {
        (first, _) if dry => grind(first),
        _ => 0,
    }
}

fn bound_and_asked_about_after_it_went() -> usize {
    let pair = sacks();
    grind(pair.0);
    match pair {
        (first, _) if heft(&first) > 2 => grind(first),
        _ => 0,
    }
}

fn what_a_load_holds_after_it_went(dry: bool) -> usize {
    let load = Load::Loose(String::from("groats"));
    drop(load);
    match load {
        Load::Loose(grain) if dry => grind(grain),
        _ => 0,
    }
}

fn a_number_bound_by_an_arm_that_asks_after_the_pair_went(dry: bool) -> u32 {
    let count = tally();
    drop(count);
    match count {
        (_, bushels) if dry => bushels,
        _ => 0,
    }
}

fn the_whole_bound_by_an_arm_that_asks_after_a_part_went(dry: bool) -> usize {
    let pair = sacks();
    grind(pair.0);
    match pair {
        both if dry => grind(both.1),
        _ => 0,
    }
}

fn bound_by_two_arms_that_ask_after_it_went(dry: bool) -> usize {
    let pair = sacks();
    grind(pair.0);
    match pair {
        (first, _) if dry => grind(first),
        (first, _) if !dry => grind(first) + 1,
        _ => 0,
    }
}

fn bound_by_an_arm_that_asks_and_by_one_that_does_not(dry: bool) -> usize {
    let pair = sacks();
    grind(pair.0);
    match pair {
        (first, _) if dry => grind(first),
        (first, _) => grind(first) + 1,
    }
}

fn bound_either_way_by_an_arm_that_asks_after_one_went(dry: bool) -> usize {
    let pair = sacks();
    grind(pair.1);
    match pair {
        (grain, _) | (_, grain) if dry => grind(grain),
        _ => 0,
    }
}

fn taken_on_an_earlier_turn_by_an_arm_that_asks(dry: bool) -> usize {
    let pair = sacks();
    let mut ground = 0;
    for _ in 0..2 {
        match pair {
            (first, _) if dry => ground += grind(first),
            _ => {}
        }
    }
    ground
}

// (once, though the arm is gone over twice: lending, and then taking)
fn taken_from_behind_a_reference_by_an_arm_that_asks(pair: &(String, String), dry: bool) -> usize {
    match *pair {
        (first, _) if dry => grind(first),
        _ => 0,
    }
}

fn one_of_a_row_given_away_by_its_own_asking(rows: Option<Vec<String>>) -> usize {
    match rows {
        Some(row) if grind(row[0]) > 2 => row.len(),
        _ => 0,
    }
}

fn given_away_by_its_own_asking() -> usize {
    let pair = sacks();
    match pair {
        (first, _) if grind(first) > 2 => 1,
        _ => 0,
    }
}

// (what an arm is lent stays lent in an asking inside its own)
fn given_away_by_an_asking_inside_its_own(load: Load, bins: usize) -> usize {
    match load {
        Load::Loose(grain) if match bins {
            1 if grind(grain) > 2 => true,
            _ => false,
        } => 1,
        _ => 0,
    }
}

fn a_part_given_away_by_its_own_asking() -> u32 {
    let sack = Sack { grain: String::from("meal"), weight: 3 };
    match sack {
        whole if grind(whole.grain) > 2 => whole.weight,
        _ => 0,
    }
}

fn taken_where_the_asking_held_and_wanted_afterwards(dry: bool) -> usize {
    let pair = sacks();
    let ground = match pair {
        (first, _) if dry => grind(first),
        _ => 0,
    };
    ground + heft(&pair.0)
}

fn taken_where_the_asking_held_and_wanted_in_the_arm(dry: bool) -> usize {
    let pair = sacks();
    match pair {
        (first, _) if dry => grind(first) + heft(&pair.0),
        _ => 0,
    }
}

fn taken_by_a_matches_that_asks() -> usize {
    let pair = sacks();
    if matches!(pair, (first, _) if heft(&first) > 2) {
        return 1;
    }
    heft(&pair.0)
}

fn main() {
    println!("{}", gone_in_the_asking_and_wanted_by_the_next_arm(Some(1)));
    println!("{}", gone_in_the_asking_and_wanted_two_arms_on(None));
    println!("{}", gone_late_in_the_asking_and_wanted_by_the_next_arm(Some(1), true));
    println!("{}", gone_in_the_asking_and_wanted_by_its_own_arm(Some(1)));
    println!("{}", gone_in_the_asking_and_wanted_afterwards(Some(1)));
    println!("{}", gone_in_one_asking_and_wanted_in_the_next(Some(9)));
    println!("{}", gone_in_one_asking_and_again_in_the_next(Some(9)));
    println!("{}", gone_in_an_asking_that_never_holds(Some(1)));
    println!("{}", gone_in_the_asking_of_a_matches(Some(1)));
    println!("{}", set_in_the_asking_of_a_matches_and_wanted_afterwards(Some(1)));
    println!("{}", set_in_the_asking_and_wanted_by_the_next_arm(Some(1)));
    println!("{}", set_in_the_asking_and_wanted_afterwards(Some(2)));
    println!("{}", bound_by_an_arm_that_asks_after_it_went(true));
    println!("{}", bound_and_asked_about_after_it_went());
    println!("{}", what_a_load_holds_after_it_went(true));
    println!("{}", what_a_load_holds_after_it_went(matches!(Load::Nothing, Load::Loose(_))));
    println!("{}", a_number_bound_by_an_arm_that_asks_after_the_pair_went(true));
    println!("{}", the_whole_bound_by_an_arm_that_asks_after_a_part_went(true));
    println!("{}", bound_by_two_arms_that_ask_after_it_went(true));
    println!("{}", bound_by_an_arm_that_asks_and_by_one_that_does_not(false));
    println!("{}", bound_either_way_by_an_arm_that_asks_after_one_went(true));
    println!("{}", taken_on_an_earlier_turn_by_an_arm_that_asks(true));
    println!("{}", taken_from_behind_a_reference_by_an_arm_that_asks(&sacks(), true));
    println!("{}", one_of_a_row_given_away_by_its_own_asking(None));
    println!("{}", given_away_by_its_own_asking());
    println!("{}", given_away_by_an_asking_inside_its_own(Load::Nothing, 1));
    println!("{}", a_part_given_away_by_its_own_asking());
    println!("{}", taken_where_the_asking_held_and_wanted_afterwards(true));
    println!("{}", taken_where_the_asking_held_and_wanted_in_the_arm(true));
    println!("{}", taken_by_a_matches_that_asks());
}
