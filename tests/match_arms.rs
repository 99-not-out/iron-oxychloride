// Where an arm of a `match` ends. An arm whose body is a block needs no comma
// after it, and what comes next is the next arm's pattern, whatever that
// begins with: a `(`, a `[`, a `-` or a `&` there is not more of the body.

fn sign(n: i32) -> &'static str {
    let mut word = "other";
    match n {
        0 => { word = "nought"; }
        -1 => { word = "one below"; }
        -5..=-2 => { word = "well below"; }
        _ => {}
    }
    word
}

fn corner(at: (i32, i32)) -> u32 {
    match at {
        (0, 0) => { return 0; }
        (0, _) => { return 1; }
        (_, 0) => { return 2; }
        _ => {}
    }
    match [at.0, at.1] {
        [1, _] => {}
        [_, 1] => { return 4; }
        [9, 9] => { return 5; }
        _ => {}
    }
    match &at.0 {
        1 => {}
        &2 => { return 6; }
        _ => {}
    }
    3
}

fn nested(n: u32, flag: bool) -> u32 {
    let mut total = 0;
    match n {
        0 => if flag { total += 1; } else { total += 2; }
        1 => match flag {
            true => { total += 10; }
            false => { total += 20; }
        }
        2 => for i in 0..3 { total += i; }
        3 => while total < 7 { total += 3; }
        4 => loop { total += 9; break; }
        _ => { total = 100; }
    }
    total
}

fn carried_on(n: u32) -> u32 {
    // a `.` after the block does carry the body on
    match n {
        0 => { n + 3 }.max(5),
        1 => if n > 0 { n + 6 } else { n }.min(2),
        _ => { n * 10 }.pow(2)
    }
}

fn main() {
    println!("{} | {} | {} | {}", sign(0), sign(-1), sign(-3), sign(8));
    for at in [(0, 0), (0, 7), (7, 0), (1, 2), (5, 1), (9, 9), (2, 3), (5, 5)] {
        print!("{} ", corner(at));
    }
    println!();
    for n in 0..6 {
        print!("{} {} ", nested(n, true), nested(n, false));
    }
    println!();
    println!("{} {} {}", carried_on(0), carried_on(1), carried_on(4));
}
