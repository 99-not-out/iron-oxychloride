// A range in a pattern may leave out its low end: `..10` and `..=9`.

const SHALLOW: i32 = 3;

fn water(depth: i32) -> &'static str {
    match depth {
        ..0 => "aground",
        0 => "awash",
        ..SHALLOW => "shoal",
        ..=9 => "coastal",
        10.. => "deep",
    }
}

fn letter(mark: char) -> &'static str {
    match mark {
        ..'a' => "before the alphabet",
        ..='m' => "first half",
        _ => "second half",
    }
}

fn pair(soundings: (u8, u8)) -> u8 {
    match soundings {
        (..5, ..=5) => 1,
        (..5, _) => 2,
        (_, ..5) => 3,
        _ => 4,
    }
}

fn main() {
    for depth in [-2, 0, 1, 3, 9, 10, 40] {
        println!("{} {}", depth, water(depth));
    }
    println!("{} / {} / {}", letter('A'), letter('m'), letter('n'));
    println!("{} {} {} {}", pair((1, 5)), pair((1, 9)), pair((9, 1)), pair((9, 9)));
    if let ..=-1 = SHALLOW - 5 {
        println!("below zero");
    }
    let low = matches!(4u8, ..5);
    println!("{}", low);
}
