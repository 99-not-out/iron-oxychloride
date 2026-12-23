// Odds and ends added while stress testing.
use std::cmp::Ordering;

const LIMIT: i32 = 10;

fn bucket(n: i32) -> &'static str {
    match n {
        i32::MIN..=-1 => "negative",
        0 => "zero",
        1..=9 => "digit",
        LIMIT..=99 => "tens",
        100.. => "big",
    }
}

fn grade(score: u8) -> char {
    match score {
        ..=59 => 'F',
        60..=69 => 'D',
        70..=79 => 'C',
        80..=89 => 'B',
        90.. => 'A',
    }
}

fn sum(xs: &[i64]) -> i64 {
    match xs {
        [] => 0,
        [first, rest @ ..] => first + sum(rest),
    }
}

fn describe(xs: &[i32]) -> String {
    match xs {
        [] => "empty".to_string(),
        [x] => format!("one: {}", x),
        [1, ..] => "starts with one".to_string(),
        [a, b] => format!("pair: {} {}", a, b),
        [first, middle @ .., last] => format!("{}..{} with {} between", first, last, middle.len()),
    }
}

fn is_palindrome(chars: &[char]) -> bool {
    match chars {
        [] | [_] => true,
        [first, middle @ .., last] => first == last && is_palindrome(middle),
    }
}

fn compare(a: &(i32, String), b: &(i32, String)) -> Ordering {
    match a.0.cmp(&b.0) {
        Ordering::Equal => a.1.len().cmp(&b.1.len()),
        other => other,
    }
}

fn main() {
    for n in [-7, 0, 5, 10, 55, 100, 12345] {
        print!("{} ", bucket(n));
    }
    println!();
    println!("{:?}", [0u8, 59, 60, 75, 89, 90, 255].iter().map(|s| grade(*s)).collect::<String>());
    println!("{} {}", sum(&[1, 2, 3, 4, 5]), sum(&[]));
    for xs in [&[][..], &[9], &[1, 2, 3], &[4, 5], &[4, 5, 6, 7]] {
        println!("{}", describe(xs));
    }
    let word: Vec<char> = "racecar".chars().collect();
    println!("{} {}", is_palindrome(&word), is_palindrome(&['a', 'b']));
    let [x, y, z] = [1.5, 2.5, 3.5];
    let [head, tail @ ..] = [10, 20, 30];
    println!("{} {:?} {}", x + y + z, tail, head);

    let mut pairs = vec![(2, "bb".to_string()), (1, "zzz".to_string()), (2, "a".to_string())];
    pairs.sort_by(compare);
    println!("{:?}", pairs);
    println!("{:?} {:?}", compare(&pairs[0], &pairs[1]), Ordering::Greater as i32);

    let mut v: Vec<i32> = (1..=10).collect();
    let middle: Vec<i32> = v.drain(3..6).collect();
    let tail: Vec<i32> = v.drain(5..).collect();
    println!("{:?} {:?} {:?}", middle, tail, v);
    let all: Vec<i32> = v.drain(..).collect();
    println!("{:?} {:?} {}", all, v, v.is_empty());

    let mut letters = vec!['a', 'b', 'c', 'd', 'e'];
    let back = letters.split_off(3);
    letters.resize(5, 'x');
    let gone = letters.swap_remove(0);
    println!("{:?} {:?} {}", letters, back, gone);
    if let Some((first, rest)) = letters.split_first() {
        println!("{} {:?}", first, rest);
    }
    if let Some(last) = letters.last_mut() {
        *last = 'z';
    }
    if let Some(slot) = letters.get_mut(1) {
        *slot = 'q';
    }
    println!("{:?} {:?}", letters, letters.split_last().map(|(l, _)| *l));

    println!("{} {} {}", f64::max(1.5, 2.5), i32::abs(-4), u32::pow(2, 10));
    println!("{:?}", [1.0f64, 4.0, 9.0].iter().copied().map(f64::sqrt).collect::<Vec<f64>>());
    println!("{:?}", "a1b22c".chars().filter(|c| c.is_ascii_digit()).collect::<String>());
    println!("{}", "Hello".chars().all(char::is_alphabetic));

    let mut it = [1, 2, 3, 10, 11, 20].iter().peekable();
    let mut runs: Vec<Vec<i32>> = Vec::new();
    while let Some(&x) = it.next() {
        let mut run = vec![x];
        while let Some(&&next) = it.peek() {
            if next != run[run.len() - 1] + 1 {
                break;
            }
            run.push(next);
            it.next();
        }
        runs.push(run);
    }
    println!("{:?}", runs);

    let nested = vec![Some(1), None, Some(3)];
    println!("{:?} {}", nested.iter().flatten().collect::<Vec<&i32>>(), nested.iter().flatten().sum::<i32>());
    println!("{:?}", vec![vec![1, 2], vec![], vec![3]].into_iter().flatten().collect::<Vec<i32>>());
    println!("{:?}", ["1", "x", "3"].iter().filter_map(|s| s.parse::<i32>().ok()).collect::<Vec<i32>>());
    println!("{:?}", ["1", "x", "3"].iter().find_map(|s| s.parse::<i32>().ok().filter(|n| *n > 1)));
    println!("{:?}", (1..=5).reduce(|a, b| a * b));
    println!("{:?}", [3, 1, 2].iter().map_while(|x| if *x != 2 { Some(x * 2) } else { None }).collect::<Vec<i32>>());
    println!("{:?}", "a=1;b=2;c".split(';').map(|kv| kv.split_once('=')).collect::<Vec<_>>());
    println!("{:?} {:?}", "path/to/file.txt".rsplit_once('/'), "noslash".rsplit_once('/'));
    println!("{:?} {:?}", "v1.2.3".strip_prefix('v'), "v1.2.3".strip_suffix(".4"));
    println!("{:?}", "one,two;three".split(|c| c == ',' || c == ';').collect::<Vec<&str>>());
    println!("{:?}", "a b c d".splitn(3, ' ').collect::<Vec<&str>>());
    println!("{:?} {:?}", "hello".rfind('l'), "hello".find("xyz"));
    println!("{}", "x-y-z".replace('-', "+"));
    let mut s = String::from("hello world");
    s.insert_str(5, ",");
    let removed = s.remove(0);
    s.insert(0, 'J');
    s.retain(|c| c != 'o');
    println!("{} {}", s, removed);
    println!("{:?} {:?}", u8::from_str_radix("zz", 36), i8::from_str_radix("80", 16));
    println!("{:?} {:?}", "12".parse::<i32>().map(|n| n * 2), "".parse::<i32>().map_err(|e| e.to_string()));
    println!("{:?}", 2.0f64.total_cmp(&-0.0));

    // a reference to a reference goes where a reference is wanted
    let load = 40u32;
    let once = &load;
    let twice = &once;
    let heavy = |w: &u32| *w > 41;
    println!("{} {} {}", pallet(twice), pallet(&&&load), heavy(twice));
    let loads = vec![39u32, 40, 41];
    println!("{} {}", loads.iter().filter(|l| pallet(l) > 41).count(), loads.iter().filter(|l| heavy(l)).count());
    let labels = vec![String::from("ab"), String::from("cde")];
    println!("{:?}", labels.iter().filter(|l| width(l) > 2).collect::<Vec<_>>());
}

fn pallet(weight: &u32) -> u32 {
    *weight + 2
}

fn width(label: &str) -> usize {
    label.len()
}
