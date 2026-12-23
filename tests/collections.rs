// Vec, String, slices, iterators, closures.

fn squares(n: u32) -> Vec<u32> {
    (1..=n).map(|i| i * i).collect()
}

fn total(xs: &[i32]) -> i32 {
    let mut sum = 0;
    for x in xs {
        sum += x;
    }
    sum
}

fn largest(xs: &Vec<i32>) -> Option<i32> {
    if xs.is_empty() {
        return None;
    }
    let mut best = xs[0];
    for &x in xs.iter() {
        if x > best {
            best = x;
        }
    }
    Some(best)
}

fn double_all(xs: &mut Vec<i32>) {
    for x in xs.iter_mut() {
        *x *= 2;
    }
}

fn bump(n: &mut i32) {
    *n += 1;
}

fn apply(f: impl Fn(i32) -> i32, x: i32) -> i32 {
    f(x)
}

fn make_adder(n: i32) -> impl Fn(i32) -> i32 {
    move |x| x + n
}

fn word_lengths(text: &str) -> Vec<(String, usize)> {
    text.split_whitespace().map(|w| (w.to_string(), w.len())).collect()
}

fn is_palindrome(s: &str) -> bool {
    let chars: Vec<char> = s.chars().filter(|c| c.is_alphanumeric()).map(|c| c.to_ascii_lowercase()).collect();
    let n = chars.len();
    for i in 0..n / 2 {
        if chars[i] != chars[n - 1 - i] {
            return false;
        }
    }
    true
}

fn main() {
    // vectors
    let mut v = Vec::new();
    v.push(3);
    v.push(1);
    v.push(4);
    v.push(1);
    v.push(5);
    println!("{:?} len {} first {:?} last {:?}", v, v.len(), v.first(), v.last());
    println!("{} {}", total(&v), total(&v[1..3]));
    println!("{:?} {:?}", largest(&v), largest(&Vec::new()));
    double_all(&mut v);
    println!("{:?}", v);
    v.sort();
    println!("{:?} contains 8: {}", v, v.contains(&8));
    v.dedup();
    v.reverse();
    println!("{:?} {:?}", v, v.iter().position(|&x| x == 6));
    v.insert(1, 99);
    let removed = v.remove(0);
    println!("{:?} removed {}", v, removed);
    v.truncate(2);
    v.extend(vec![7, 8, 9]);
    println!("{:?} {:?} {:?}", v, v.get(1), v.get(10));
    v[0] = -1;
    v.swap(0, 4);
    println!("{:?}", v);

    let mut counter = 0;
    bump(&mut counter);
    bump(&mut counter);
    bump(&mut v[1]);
    println!("{} {:?}", counter, v);

    // iterators
    println!("{:?}", squares(6));
    let evens: Vec<u32> = squares(10).into_iter().filter(|x| x % 2 == 0).collect();
    println!("{:?}", evens);
    let s: u32 = squares(10).iter().sum();
    let p: u64 = (1..=10u64).product();
    println!("{} {}", s, p);
    println!("{:?} {:?}", evens.iter().max(), evens.iter().min());
    println!("{} {}", evens.iter().any(|&x| x > 50), evens.iter().all(|&x| x > 50));
    println!("{}", (1..100).filter(|n| n % 7 == 0).count());
    println!("{:?}", (0..5).rev().collect::<Vec<i32>>());
    println!("{:?}", (0..20).step_by(5).collect::<Vec<_>>());
    println!("{:?}", evens.iter().enumerate().map(|(i, x)| i as u32 * x).collect::<Vec<u32>>());
    println!("{:?}", evens.iter().zip(squares(3).iter()).map(|(a, b)| a + b).collect::<Vec<u32>>());
    println!("{:?}", (1..4).chain(7..9).collect::<Vec<i32>>());
    println!("{:?}", (1..10).skip(2).take(3).collect::<Vec<i32>>());
    println!("{:?}", (1..10).take_while(|x| x * x < 30).collect::<Vec<i32>>());
    println!("{}", (1..=4).fold(0, |acc, x| acc * 10 + x));
    println!("{:?} {:?}", (1..10).find(|x| x % 4 == 0), (1..10).find(|x| *x > 40));
    println!("{:?}", vec!["a", "b", "c"].iter().map(|s| s.to_uppercase()).collect::<Vec<String>>());
    let nested = vec![vec![1, 2], vec![3], vec![]];
    println!("{:?} {}", nested, nested.iter().map(|v| v.len()).sum::<usize>());
    let mut grid = vec![vec![0; 3]; 2];
    grid[1][2] = 7;
    grid[0][0] = 1;
    println!("{:?}", grid);
    let arr = [10, 20, 30];
    let mut arr2 = arr;
    arr2[0] = 0;
    println!("{:?} {:?} {}", arr, arr2, arr.len());
    let mut acc = Vec::new();
    for (i, x) in arr.iter().enumerate() {
        acc.push(i as i32 + x);
    }
    println!("{:?}", acc);

    // closures
    let k = 10;
    let add_k = |x: i32| x + k;
    println!("{} {}", add_k(5), apply(add_k, 7));
    println!("{}", apply(|x| x * x, 9));
    let add5 = make_adder(5);
    println!("{}", add5(1));
    let mut calls = 0;
    let mut tick = || {
        calls += 1;
        calls
    };
    tick();
    tick();
    println!("calls = {}", calls);
    let fs: Vec<Box<dyn Fn(i32) -> i32>> = vec![Box::new(|x| x + 1), Box::new(|x| x * 2)];
    println!("{:?}", fs.iter().map(|f| f(10)).collect::<Vec<i32>>());
    let mut makers = Vec::new();
    for i in 0..3 {
        makers.push(move || i * 100);
    }
    println!("{:?}", makers.iter().map(|f| f()).collect::<Vec<i32>>());

    // strings
    let mut s = String::from("hello");
    s.push_str(", world");
    s.push('!');
    println!("{} {} {}", s, s.len(), s.to_uppercase());
    println!("{:?} {:?}", s.find("world"), s.find("xyz"));
    println!("{} {} {}", s.contains("lo, w"), s.starts_with("hell"), s.ends_with("?"));
    println!("{}", s.replace("l", "L"));
    println!("{:?}", &s[7..12]);
    println!("{:?}", "  padded  ".trim());
    println!("{:?}", "a,b,,c".split(',').collect::<Vec<&str>>());
    println!("{:?}", word_lengths("the quick brown fox"));
    println!("{}", "abc".chars().rev().collect::<String>());
    println!("{} {}", is_palindrome("A man, a plan, a canal: Panama"), is_palindrome("nope"));
    println!("{:?} {:?}", "42".parse::<i32>(), "4x2".parse::<i32>().is_err());
    let n: f64 = "2.5".parse().unwrap();
    println!("{}", n * 2.0);
    let joined = vec!["x", "y", "z"].join("-");
    println!("{} {}", joined, "ab".repeat(3));
    let greeting = format!("{}-{:03}-{:>6}|{:<6}|{:^6}|", "id", 7, "r", "l", "c");
    println!("{}", greeting);
    let t = s.clone() + " again";
    println!("{} / {}", s, t);
    println!("{}", "é".len());
    for (i, c) in "héllo".char_indices() {
        print!("{}:{} ", i, c);
    }
    println!();
    let mut words: Vec<String> = "delta alpha charlie bravo".split(' ').map(String::from).collect();
    words.sort();
    println!("{:?}", words);
    println!("{}", 'a' < 'b' && "apple" < "banana" && String::from("a") == "a");
    let ch = 'Z';
    println!("{} {} {} {:?}", ch.is_uppercase(), ch.to_ascii_lowercase(), ch as u8, '7'.to_digit(10));
}
