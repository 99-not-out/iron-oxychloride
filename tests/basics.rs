// Functions, integers, arithmetic, control flow.

fn add(a: u32, b: u32) -> u32 {
    a.wrapping_add(b)
}

fn fib(n: u64) -> u64 {
    if n < 2 { n } else { fib(n - 1) + fib(n - 2) }
}

fn gcd(a: u64, b: u64) -> u64 {
    let mut a = a;
    let mut b = b;
    while b != 0 {
        let t = b;
        b = a % b;
        a = t;
    }
    a
}

fn collatz(mut n: u64) -> u32 {
    let mut steps = 0;
    while n != 1 {
        n = if n % 2 == 0 { n / 2 } else { 3 * n + 1 };
        steps += 1;
    }
    steps
}

fn classify(n: i32) -> &'static str {
    if n < 0 {
        "negative"
    } else if n == 0 {
        "zero"
    } else if n < 10 {
        "small"
    } else {
        "large"
    }
}

fn sum_to(n: i64) -> i64 {
    let mut total = 0;
    for i in 1..=n {
        total += i;
    }
    total
}

fn first_multiple(of: u32, above: u32) -> u32 {
    let mut n = above + 1;
    loop {
        if n % of == 0 {
            break n;
        }
        n += 1;
    }
}

fn main() {
    println!("add = {}", add(1, 2));
    println!("wrap = {}", add(4294967295, 2));
    println!("fib(20) = {}", fib(20));
    println!("gcd = {}", gcd(1071, 462));
    println!("collatz(27) = {}", collatz(27));
    for n in [-5, 0, 7, 12] {
        println!("{} is {}", n, classify(n));
    }
    println!("sum = {}", sum_to(100));
    println!("first multiple = {}", first_multiple(7, 50));

    // integer behaviour
    let a: i32 = -7;
    println!("{} {} {} {}", a / 2, a % 2, a.rem_euclid(2), a.abs());
    println!("{} {}", 7u8 as i8, 200u8 as i8);
    println!("{} {}", -1i32 as u32, 3.99f64 as i32);
    println!("{} {} {}", 1u32 << 5, 0xffu8 >> 3, !0u8);
    println!("{} {}", i32::MAX, i64::MIN);
    println!("{:?} {:?}", 250u8.checked_add(10), 250u8.checked_add(5));
    println!("{} {}", 250u8.wrapping_add(10), 250u8.saturating_add(10));
    println!("{}", 2i32.pow(10));
    println!("{}", u128::MAX);
    let big: u128 = 1 << 100;
    println!("{}", big * 3);

    // nested loops with labels
    let mut found = (0, 0);
    'outer: for i in 1..10 {
        for j in 1..10 {
            if i * j == 42 {
                found = (i, j);
                break 'outer;
            }
        }
    }
    println!("found {:?}", found);

    let mut count = 0;
    for i in 0..20 {
        if i % 3 == 0 {
            continue;
        }
        count += 1;
    }
    println!("count = {}", count);

    // shadowing and blocks as expressions
    let x = 5;
    let x = x * 2;
    let y = {
        let z = x + 1;
        z * z
    };
    println!("x = {}, y = {}", x, y);

    // booleans and chars
    let t = true;
    let c = 'x';
    println!("{} {} {} {}", t && !false, t || false, c, c as u32);
    println!("{}", if x > 5 && y > 100 { "both" } else { "not both" });
}
