// Nothing is a Wreck: a value of a type that has no values cannot be. Where a
// match is given one by value, no arm is owed for it. Behind a reference
// rustc does not count on that, and an arm is owed all the same: for the
// variant that holds one, for a slice of some, for the Wreck itself.

enum Wreck {}

enum Find {
    Coin(u8),
    Hull(Wreck),
    Nothing,
}

struct Claim {
    wreck: Wreck,
    share: u8,
}

// by value no arm is owed for a Hull: one is for Nothing
fn by_value(find: Find) -> u8 {
    match find {
        Find::Coin(n) => n,
    }
}

fn lent(find: &Find) -> u8 {
    match find {
        Find::Coin(n) => *n,
        Find::Nothing => 0,
    }
}

// what is owed for what can be comes first
fn lent_to_be_changed(find: &mut Find) -> u8 {
    match find {
        Find::Coin(n) => *n,
    }
}

fn a_result(found: &Result<u8, Wreck>) -> u8 {
    match found {
        Ok(n) => *n,
    }
}

fn further_in(found: Option<&Result<u8, Wreck>>, held: (bool, &Find)) -> u8 {
    let n = match found {
        Some(Ok(n)) => *n,
        None => 0,
    };
    match held {
        (true, Find::Coin(m)) => n + m,
        (_, Find::Nothing) => n,
        (false, Find::Coin(_)) => 0,
    }
}

fn the_wreck_itself(wreck: &Wreck, late: bool) -> u8 {
    match wreck {
        &_ if late => 0,
    }
}

fn with_no_arms(wreck: &Wreck) -> u8 {
    match wreck {}
}

fn a_claim(claim: &Claim, late: bool) -> u8 {
    match claim {
        &_ if late => 0,
    }
}

fn some_of_them(wrecks: &[Wreck], pair: &[Wreck; 2], late: bool) -> u8 {
    let n = match wrecks {
        [] => 0,
    };
    let m = match wrecks {
        [] => 0,
        [_] => 1,
        [_, _, ..] if late => 2,
    };
    match pair {
        &_ if late => n,
    }
}

// by value all of these take whatever they are given
fn in_a_let(found: &Result<u8, Wreck>, owned: Result<u8, Wreck>) -> u8 {
    let Ok(n) = found;
    let Ok(m) = owned;
    *n + m
}

fn in_a_parameter(&Ok(n): &Result<u8, Wreck>, Ok(m): Result<u8, Wreck>) -> u8 {
    n + m
}

fn in_a_loop(lent: &[Result<u8, Wreck>], owned: Vec<Result<u8, Wreck>>) -> u8 {
    let mut sum = 0;
    for Ok(n) in lent {
        sum += n;
    }
    for Ok(n) in owned {
        sum += n;
    }
    sum
}

fn main() {
    println!("{}", by_value(Find::Coin(1)));
    println!("{}", lent(&Find::Coin(1)));
    println!("{}", lent_to_be_changed(&mut Find::Coin(1)));
    println!("{}", a_result(&Ok(1)));
    println!("{}", further_in(None, (true, &Find::Nothing)));
    println!("{}", in_a_let(&Ok(1), Ok(1)));
    println!("{}", in_a_parameter(&Ok(1), Ok(1)));
    println!("{}", in_a_loop(&[Ok(1)], vec![Ok(1)]));
}
