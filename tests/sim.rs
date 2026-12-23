// A small inventory simulation plus assorted number crunching.
#[derive(Debug, Clone, Copy, PartialEq)]
enum Category {
    Tool,
    Toy,
    Food,
}

#[derive(Debug, Clone)]
struct Item {
    id: u32,
    name: String,
    category: Category,
    price_cents: u64,
    stock: i32,
}

#[derive(Debug)]
enum StockError {
    Unknown(u32),
    Insufficient { id: u32, wanted: i32, have: i32 },
}

struct Inventory {
    items: Vec<Item>,
    log: Vec<String>,
}

impl Inventory {
    fn new() -> Inventory {
        Inventory { items: Vec::new(), log: Vec::new() }
    }

    fn add(&mut self, name: &str, category: Category, price_cents: u64, stock: i32) -> u32 {
        let id = self.items.len() as u32 + 100;
        self.items.push(Item { id, name: name.to_string(), category, price_cents, stock });
        self.log.push(format!("added {}", name));
        id
    }

    fn find(&self, id: u32) -> Option<&Item> {
        self.items.iter().find(|item| item.id == id)
    }

    fn find_mut(&mut self, id: u32) -> Option<&mut Item> {
        self.items.iter_mut().find(|item| item.id == id)
    }

    fn sell(&mut self, id: u32, quantity: i32) -> Result<u64, StockError> {
        let item = self.find_mut(id).ok_or(StockError::Unknown(id))?;
        if item.stock < quantity {
            return Err(StockError::Insufficient { id, wanted: quantity, have: item.stock });
        }
        item.stock -= quantity;
        let total = item.price_cents * quantity as u64;
        let line = format!("sold {} x {}", quantity, item.name);
        self.log.push(line);
        Ok(total)
    }

    fn value(&self) -> u64 {
        self.items.iter().map(|i| i.price_cents * i.stock.max(0) as u64).sum()
    }

    fn by_category(&self, category: Category) -> Vec<&str> {
        self.items.iter().filter(|i| i.category == category).map(|i| i.name.as_str()).collect()
    }
}

fn dollars(cents: u64) -> String {
    format!("${}.{:02}", cents / 100, cents % 100)
}

fn fnv1a(data: &str) -> u64 {
    let mut hash: u64 = 0xcbf29ce484222325;
    for byte in data.bytes() {
        hash ^= byte as u64;
        hash = hash.wrapping_mul(0x100000001b3);
    }
    hash
}

fn ackermann(m: u64, n: u64) -> u64 {
    if m == 0 {
        n + 1
    } else if n == 0 {
        ackermann(m - 1, 1)
    } else {
        ackermann(m - 1, ackermann(m, n - 1))
    }
}

fn hanoi(n: u32, from: char, to: char, via: char, moves: &mut Vec<(char, char)>) {
    if n == 0 {
        return;
    }
    hanoi(n - 1, from, via, to, moves);
    moves.push((from, to));
    hanoi(n - 1, via, to, from, moves);
}

fn multiply(a: &[[i64; 2]; 2], b: &[[i64; 2]; 2]) -> [[i64; 2]; 2] {
    let mut out = [[0i64; 2]; 2];
    for i in 0..2 {
        for j in 0..2 {
            for k in 0..2 {
                out[i][j] += a[i][k] * b[k][j];
            }
        }
    }
    out
}

fn fib_matrix(n: u32) -> i64 {
    let mut result = [[1, 0], [0, 1]];
    let mut base = [[1, 1], [1, 0]];
    let mut k = n;
    while k > 0 {
        if k & 1 == 1 {
            result = multiply(&result, &base);
        }
        base = multiply(&base, &base);
        k >>= 1;
    }
    result[0][1]
}

fn gcd(a: u64, b: u64) -> u64 {
    if b == 0 { a } else { gcd(b, a % b) }
}

fn sieve(limit: usize) -> Vec<usize> {
    let mut is_prime = vec![true; limit + 1];
    is_prime[0] = false;
    if limit >= 1 {
        is_prime[1] = false;
    }
    let mut i = 2;
    while i * i <= limit {
        if is_prime[i] {
            let mut j = i * i;
            while j <= limit {
                is_prime[j] = false;
                j += i;
            }
        }
        i += 1;
    }
    (0..=limit).filter(|&n| is_prime[n]).collect()
}

fn bubble_sort(values: &mut [i32]) -> usize {
    let mut swaps = 0;
    let n = values.len();
    for i in 0..n {
        let mut swapped = false;
        for j in 0..n - 1 - i {
            if values[j] > values[j + 1] {
                values.swap(j, j + 1);
                swaps += 1;
                swapped = true;
            }
        }
        if !swapped {
            break;
        }
    }
    swaps
}

fn to_binary(mut n: u32) -> String {
    if n == 0 {
        return "0".to_string();
    }
    let mut digits = Vec::new();
    while n > 0 {
        digits.push(if n % 2 == 0 { '0' } else { '1' });
        n /= 2;
    }
    digits.iter().rev().collect()
}

fn main() {
    let mut shop = Inventory::new();
    let hammer = shop.add("hammer", Category::Tool, 1299, 10);
    let robot = shop.add("robot", Category::Toy, 2450, 3);
    let _apple = shop.add("apple", Category::Food, 45, 200);
    let wrench = shop.add("wrench", Category::Tool, 899, 0);

    println!("{}", dollars(shop.value()));
    for (id, quantity) in [(hammer, 3), (robot, 5), (999, 1), (wrench, 1), (robot, 3)] {
        match shop.sell(id, quantity) {
            Ok(total) => println!("sold for {}", dollars(total)),
            Err(StockError::Unknown(id)) => println!("no item {}", id),
            Err(StockError::Insufficient { id, wanted, have }) => {
                println!("item {}: wanted {} but only {} left", id, wanted, have)
            }
        }
    }
    println!("{} {:?}", dollars(shop.value()), shop.by_category(Category::Tool));
    println!("{:?}", shop.find(robot).map(|i| (i.name.clone(), i.stock)));
    println!("{:?}", shop.find(7).is_none());
    if let Some(item) = shop.find_mut(hammer) {
        item.price_cents = item.price_cents * 9 / 10;
        item.name.push_str(" (sale)");
    }
    println!("{:?}", shop.find(hammer));
    println!("{}", shop.log.join("; "));
    let mut sorted = shop.items.clone();
    sorted.sort_by(|a, b| b.stock.cmp(&a.stock).then(a.id.cmp(&b.id)));
    println!("{:?}", sorted.iter().map(|i| (i.id, i.stock)).collect::<Vec<_>>());
    let out_of_stock: Vec<u32> = shop.items.iter().filter(|i| i.stock == 0).map(|i| i.id).collect();
    println!("{:?} {}", out_of_stock, shop.items.iter().any(|i| i.category == Category::Food));

    println!("{:016x} {:x}", fnv1a("hello"), fnv1a(""));
    println!("{} {}", ackermann(2, 3), ackermann(3, 3));
    let mut moves = Vec::new();
    hanoi(4, 'A', 'C', 'B', &mut moves);
    println!("{} {:?} {:?}", moves.len(), moves[0], moves[moves.len() - 1]);
    println!("{} {} {}", fib_matrix(10), fib_matrix(50), fib_matrix(60));
    println!("{} {}", gcd(1071, 462), gcd(17, 5));
    let primes = sieve(60);
    println!("{:?} {}", primes, primes.len());
    let mut values = [5, 2, 9, 1, 5, 6, -3];
    let swaps = bubble_sort(&mut values);
    println!("{:?} {}", values, swaps);
    println!("{} {} {}", to_binary(0), to_binary(10), to_binary(255));
    println!("{:?}", (1..=5).map(|n| to_binary(1 << n)).collect::<Vec<String>>());
    let total: u64 = (1..=20u64).product();
    println!("{} {}", total, u64::MAX / total);
    let mut state = 12345u32;
    let randoms: Vec<u32> = (0..5)
        .map(|_| {
            state ^= state << 13;
            state ^= state >> 17;
            state ^= state << 5;
            state % 100
        })
        .collect();
    println!("{:?}", randoms);
}
