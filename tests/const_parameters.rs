// Functions with a const parameter: what says its value, and what it is in the body.

const ROWS: usize = 3;

fn total<const N: usize>(numbers: [i32; N]) -> i32 {
    let mut sum = 0;
    for n in numbers {
        sum += n;
    }
    sum
}

fn count<const N: usize>(_: &[u8; N]) -> usize {
    N
}

fn blank<const N: usize>() -> [u8; N] {
    [0; N]
}

fn joined<T: Copy + Default, const A: usize, const B: usize>(a: [T; A], b: [T; B]) -> Vec<T> {
    let mut all = vec![T::default(); A + B];
    all[..A].copy_from_slice(&a);
    all[A..].copy_from_slice(&b);
    all
}

fn first_of<T: Copy, const N: usize>(items: &[T]) -> Option<[T; N]> {
    if items.len() < N {
        return None;
    }
    let mut out = [items[0]; N];
    for i in 0..N {
        out[i] = items[i];
    }
    Some(out)
}

fn grid<const W: usize, const H: usize>(fill: char) -> [[char; W]; H] {
    [[fill; W]; H]
}

fn turned<const W: usize, const H: usize>(from: [[i32; W]; H]) -> [[i32; H]; W] {
    let mut to = [[0; H]; W];
    for y in 0..H {
        for x in 0..W {
            to[x][y] = from[y][x];
        }
    }
    to
}

fn scaled<const BY: i32>(n: i32) -> i32 {
    n * BY
}

fn spoken<const LOUD: bool>(word: &str) -> String {
    if LOUD {
        word.to_uppercase()
    } else {
        word.to_string()
    }
}

fn ruled<const MARK: char>(len: usize) -> String {
    let mut line = String::new();
    for _ in 0..len {
        line.push(MARK);
    }
    line
}

fn low_bits<const MASK: u8>(n: u8) -> u8 {
    n & MASK
}

// one parameter handed on, and a closure and a `match` that use it
fn twice<const N: usize>(xs: [i32; N]) -> i32 {
    let by_len = |x: i32| x * N as i32;
    by_len(total::<N>(xs)) + total(xs)
}

fn size_word<const N: usize>() -> &'static str {
    match N {
        0 => "none",
        1..=4 => "few",
        _ => "many",
    }
}

// a parameter of its own, of the same name, in a function inside
fn outer<const N: usize>() -> usize {
    fn inner<const N: usize>() -> usize {
        N * 100
    }
    inner::<2>() + N
}

mod deep {
    pub const LIMIT: usize = 2;

    pub fn limited<const N: usize>() -> usize {
        if N > LIMIT {
            LIMIT
        } else {
            N
        }
    }
}

fn borrowed<const N: usize>() -> &'static usize {
    &N
}

fn main() {
    println!("{} {} {}", total([1, 2, 3]), total([10]), total([]));
    println!("{} {}", count(b"seven"), count(&[1, 2]));
    println!("{:?}", blank::<3>());
    let four: [u8; 4] = blank();
    println!("{:?} {}", four, blank::<ROWS>().len());
    println!("{:?}", blank::<{ ROWS * 2 - 1 }>());
    println!("{:?}", joined([1, 2], [3, 4, 5]));
    println!("{:?}", joined(['a'], []));
    println!("{:?}", first_of::<_, 2>(&[7, 8, 9]));
    println!("{:?}", first_of::<u8, 5>(&[7, 8, 9]));
    if let Some([a, b, c]) = first_of(&["x", "y", "z", "w"]) {
        println!("{a}{b}{c}");
    }
    println!("{:?}", grid::<2, 3>('.'));
    println!("{:?}", turned([[1, 2, 3], [4, 5, 6]]));
    println!("{} {}", scaled::<3>(5), scaled::<-2>(5));
    println!("{} {}", spoken::<true>("hello"), spoken::<false>("hello"));
    println!("{}", spoken::<{ ROWS > 2 && !false }>("odd"));
    println!("{}{}", ruled::<'='>(4), ruled::<'-'>(3));
    println!(
        "{} {}",
        low_bits::<0x0f>(0xab),
        low_bits::<{ 1 << 7 }>(0xff)
    );
    println!("{}", twice([1, 2, 3]));
    println!(
        "{} {} {}",
        size_word::<0>(),
        size_word::<4>(),
        size_word::<9>()
    );
    println!("{}", outer::<7>());
    println!(
        "{} {}",
        deep::limited::<1>(),
        deep::limited::<{ deep::LIMIT + 5 }>()
    );
    println!(
        "{} {}",
        borrowed::<6>(),
        usize::MAX == *borrowed::<{ usize::MAX }>()
    );
    let made: Vec<[u8; 2]> = (0..2).map(|_| blank()).collect();
    println!("{:?}", made);
    let handed: fn([i32; 2]) -> i32 = total;
    println!("{} {:?}", handed([4, 5]), [[1, 2], [3, 4]].map(total));
}
