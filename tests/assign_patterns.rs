// Assignment to a pattern: `(a, b) = (b, a)`. The right-hand side is worked out first,
// then its parts are stored, from left to right.
struct Crate {
    weight: u32,
    label: String,
}

struct Pair(i32, i32);

fn bounds(items: &[i32]) -> (i32, i32) {
    let mut low = items[0];
    let mut high = items[0];
    for &item in items {
        (low, high) = (low.min(item), high.max(item));
    }
    (low, high)
}

fn fibonacci(n: u32) -> u64 {
    let (mut a, mut b) = (0u64, 1u64);
    for _ in 0..n {
        (a, b) = (b, a + b);
    }
    a
}

fn noted(log: &mut Vec<&'static str>, name: &'static str, value: i32) -> i32 {
    log.push(name);
    value
}

fn main() {
    // a swap, with no third variable in sight
    let mut port = 1;
    let mut starboard = 2;
    (port, starboard) = (starboard, port);
    println!("{} {}", port, starboard);
    println!("{} {:?}", fibonacci(30), bounds(&[4, -2, 9, 0]));

    // variables that were declared and not yet given a value
    let (first, second);
    (first, second) = ("bow", "stern");
    println!("{} {}", first, second);

    // `_` throws a part away, `..` any number of them
    let mut depth = 0;
    let mut heading;
    (depth, _) = (depth + 12, "ignored");
    (heading, ..) = (270, 'w', 0.5);
    println!("{} {}", depth, heading);
    (.., heading) = ('e', 90);
    (depth, .., heading) = (3, 2, 1, heading + 1);
    println!("{} {}", depth, heading);

    // arrays and slices, nested as deep as you like
    let mut grid = [0; 3];
    [grid[0], grid[1], grid[2]] = [7, 8, 9];
    println!("{:?}", grid);
    let mut tail = 0;
    [depth, .., tail] = [1, 2, 3, 4];
    [_, heading, ..] = grid;
    println!("{} {} {}", depth, tail, heading);
    let mut cell = (0, [0, 0], (0, 'a'));
    (cell.0, [cell.1[1], _], (_, cell.2.1)) = (5, [6, 7], (8, 'z'));
    println!("{:?}", cell);

    // the places may be elements, fields, and what a `&mut` points to
    let mut tally = vec![10, 20, 30];
    (tally[0], tally[2]) = (tally[2], tally[0]);
    println!("{:?}", tally);
    let mut hold = Crate { weight: 0, label: String::new() };
    (hold.weight, hold.label) = (40, String::from("tea"));
    println!("{} {}", hold.weight, hold.label);
    let mut gauge = 0;
    let needle = &mut gauge;
    (*needle, depth) = (99, 0);
    println!("{} {}", gauge, depth);

    // structs: by field name, by position, or with the rest ignored
    let mut weight = 0;
    let mut label = String::new();
    Crate { weight, label } = Crate { weight: 15, label: String::from("salt") };
    println!("{} {}", weight, label);
    Crate { weight, .. } = hold;
    let mut x = 0;
    let mut y = 0;
    Pair(x, y) = Pair(3, -3);
    Crate { label: label, weight: _ } = Crate { weight: 1, label: String::from("rope") };
    println!("{} {} {} {}", weight, x, y, label);

    // the right-hand side first, then the places from left to right
    let mut log = Vec::new();
    let mut slots = [0; 2];
    (slots[noted(&mut log, "first place", 1) as usize], slots[noted(&mut log, "second place", 0) as usize]) =
        (noted(&mut log, "first value", 11), noted(&mut log, "second value", 22));
    println!("{:?} {:?}", slots, log);

    // it is an expression of type (), like any other assignment
    let nothing = (x, y) = (y, x);
    println!("{:?} {} {}", nothing, x, y);
}
