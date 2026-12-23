// Iterators, closures, vectors.
#[derive(Debug, Clone, PartialEq)]
struct Employee {
    name: String,
    dept: u8,
    salary: u32,
}

fn make_adder(n: i32) -> impl Fn(i32) -> i32 {
    move |x| x + n
}

fn apply_twice(f: impl Fn(i32) -> i32, x: i32) -> i32 {
    f(f(x))
}

fn compose(f: Box<dyn Fn(i32) -> i32>, g: Box<dyn Fn(i32) -> i32>) -> Box<dyn Fn(i32) -> i32> {
    Box::new(move |x| g(f(x)))
}

fn primes() -> Vec<u32> {
    (2..60u32).filter(|n| (2..*n).take_while(|d| d * d <= *n).all(|d| n % d != 0)).collect()
}

fn main() {
    let v = vec![3, 1, 4, 1, 5, 9, 2, 6, 5, 3];
    println!("{} {} {:?} {:?}", v.iter().sum::<i32>(), v.iter().product::<i32>(), v.iter().max(), v.iter().min());
    println!("{:?}", v.iter().map(|x| x * x).filter(|x| x % 2 == 1).collect::<Vec<i32>>());
    println!("{:?}", v.iter().enumerate().filter(|(i, _)| i % 3 == 0).map(|(_, x)| *x).collect::<Vec<i32>>());
    println!("{:?}", v.iter().zip(v.iter().skip(1)).map(|(a, b)| b - a).collect::<Vec<i32>>());
    println!("{:?}", v.iter().rev().take(3).collect::<Vec<&i32>>());
    println!("{:?}", v.iter().skip_while(|x| **x != 5).step_by(2).copied().collect::<Vec<i32>>());
    println!("{} {}", v.iter().any(|&x| x > 8), v.iter().all(|&x| x > 1));
    println!("{:?} {:?}", v.iter().position(|&x| x == 5), v.iter().rposition(|&x| x == 5));
    println!("{:?} {:?}", v.iter().find(|&&x| x > 4), v.iter().find(|&&x| x > 40));
    println!("{}", v.iter().fold(String::new(), |acc, x| format!("{}{}", acc, x)));
    println!("{:?}", v.iter().scan(0, |sum, x| { *sum += x; Some(*sum) }).collect::<Vec<i32>>());
    println!("{:?}", v.chunks(3).map(|c| c.iter().sum::<i32>()).collect::<Vec<i32>>());
    println!("{:?}", v.windows(2).filter(|w| w[0] < w[1]).count());
    println!("{:?}", v.iter().max_by_key(|x| (**x as i32 - 4).abs()));
    println!("{:?}", v.iter().min_by(|a, b| b.cmp(a)));
    println!("{:?}", v.iter().flat_map(|x| vec![*x; (*x % 3) as usize]).collect::<Vec<i32>>());
    println!("{:?}", (1..=4).flat_map(|i| (1..=i).map(move |j| i * j)).collect::<Vec<i32>>());
    println!("{:?}", v.iter().copied().chain(100..103).last());
    println!("{:?}", (1..=3).cycle().take(7).collect::<Vec<i32>>());
    let (even, odd): (Vec<i32>, Vec<i32>) = v.iter().partition(|x| *x % 2 == 0);
    println!("{:?} {:?}", even, odd);
    let (xs, ys): (Vec<i32>, Vec<char>) = vec![(1, 'a'), (2, 'b')].into_iter().unzip();
    println!("{:?} {:?}", xs, ys);
    println!("{:?}", primes());

    let mut sorted = v.clone();
    sorted.sort();
    sorted.dedup();
    println!("{:?} {:?} {:?}", sorted, sorted.binary_search(&5), sorted.binary_search(&7));
    sorted.sort_by(|a, b| b.cmp(a));
    sorted.reverse();
    sorted.retain(|x| x % 3 != 0);
    sorted.insert(1, 42);
    sorted.swap(0, 2);
    println!("{:?} {} {:?} {:?}", sorted, sorted.contains(&42), sorted.first(), sorted.last());
    let removed = sorted.remove(0);
    sorted.extend(vec![7, 8]);
    sorted.extend_from_slice(&[9]);
    sorted.truncate(5);
    println!("{} {:?} {:?}", removed, sorted, sorted.iter().rev().collect::<Vec<_>>());
    let drained: Vec<i32> = sorted.drain(1..3).collect();
    println!("{:?} {:?} {:?}", drained, sorted, sorted.split_at(1));
    let mut grid = vec![vec![0; 4]; 3];
    for (r, row) in grid.iter_mut().enumerate() {
        for (c, cell) in row.iter_mut().enumerate() {
            *cell = r * 4 + c;
        }
    }
    grid[1][2] *= 10;
    println!("{:?} {}", grid, grid.iter().map(|row| row.len()).sum::<usize>());
    println!("{:?}", grid.concat().iter().filter(|x| **x > 8).count());
    println!("{:?}", [[1, 2], [3, 4]].concat());
    println!("{:?}", vec!["a", "b", "c"].join("-"));

    let staff = vec![
        Employee { name: "Ada".to_string(), dept: 1, salary: 120 },
        Employee { name: "Bob".to_string(), dept: 2, salary: 80 },
        Employee { name: "Cy".to_string(), dept: 1, salary: 95 },
        Employee { name: "Di".to_string(), dept: 2, salary: 110 },
    ];
    let mut by_pay = staff.clone();
    by_pay.sort_by(|a, b| b.salary.cmp(&a.salary).then(a.name.cmp(&b.name)));
    println!("{:?}", by_pay.iter().map(|e| e.name.as_str()).collect::<Vec<&str>>());
    for dept in 1..=2 {
        let members: Vec<&Employee> = staff.iter().filter(|e| e.dept == dept).collect();
        let total: u32 = members.iter().map(|e| e.salary).sum();
        println!("dept {}: {} people, average {:.1}", dept, members.len(), total as f64 / members.len() as f64);
    }
    let richest = staff.iter().max_by_key(|e| e.salary).unwrap();
    println!("{} {}", richest.name, staff.iter().filter(|e| e.name.len() == 2).count());

    let add5 = make_adder(5);
    let mut counter = 0;
    let mut bump = || { counter += 3; counter };
    bump();
    bump();
    println!("{} {} {}", add5(1), apply_twice(&add5, 1), counter);
    let pipeline = compose(Box::new(|x| x + 1), Box::new(|x| x * 10));
    println!("{}", pipeline(4));
    let fs: Vec<Box<dyn Fn(i32) -> i32>> = vec![Box::new(|x| x + 1), Box::new(|x| x * x), Box::new(move |x| x - counter)];
    println!("{:?}", fs.iter().map(|f| f(7)).collect::<Vec<i32>>());
    let mut log: Vec<String> = Vec::new();
    let mut record = |msg: &str| log.push(msg.to_uppercase());
    record("first");
    record("second");
    println!("{:?}", log);
    let total: i32 = (1..=10).filter(|n| n % 2 == 0).map(|n| n * n).sum();
    let count = (1..=100).filter(|n| n % 7 == 0).count();
    let avg = (1..=10).map(|n| n as f64).sum::<f64>() / 10.0;
    println!("{} {} {}", total, count, avg);
    let mut fib = vec![1u64, 1];
    while fib.len() < 15 {
        let n = fib.len();
        fib.push(fib[n - 1] + fib[n - 2]);
    }
    println!("{:?}", &fib[10..]);
    let mut it = fib.iter().peekable();
    let mut below = 0;
    while let Some(x) = it.next() {
        if let Some(next) = it.peek() {
            if **next > 100 { below = *x; break; }
        }
    }
    println!("{}", below);
}
