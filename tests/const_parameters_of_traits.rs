// Impls for arrays of any length, traits with a const parameter, and impls that differ by a value.
use std::fmt::Debug;

trait Wide {
    const WIDTH: usize;
    fn wide(&self) -> usize;
    fn twice(&self) -> usize {
        self.wide() * 2 + Self::WIDTH
    }
}

impl<T, const N: usize> Wide for [T; N] {
    const WIDTH: usize = N;
    fn wide(&self) -> usize {
        self.len() + N
    }
}

struct Door<const OPEN: bool>;

impl Door<true> {
    fn shut(self) -> Door<false> {
        Door
    }
    fn state(&self) -> &'static str {
        "open"
    }
}

impl Door<false> {
    fn open(self) -> Door<true> {
        Door
    }
    fn state(&self) -> &'static str {
        "shut"
    }
}

trait Greeting {
    fn greeting(&self) -> String;
}

impl Greeting for Door<true> {
    fn greeting(&self) -> String {
        "come in".to_string()
    }
}

impl Greeting for Door<false> {
    fn greeting(&self) -> String {
        "knock".to_string()
    }
}

trait Chunk<const N: usize> {
    fn chunk(&self, at: usize) -> [u8; N];

    fn bytes_in_all(&self, chunks: usize) -> usize {
        chunks * N
    }

    fn sum(&self, at: usize) -> u32 {
        self.chunk(at).iter().map(|&b| u32::from(b)).sum()
    }
}

struct Count;

impl Chunk<2> for Count {
    fn chunk(&self, at: usize) -> [u8; 2] {
        [at as u8, at as u8 + 1]
    }
}

impl Chunk<4> for Count {
    fn chunk(&self, at: usize) -> [u8; 4] {
        [at as u8; 4]
    }
}

struct Repeated(u8);

impl<const N: usize> Chunk<N> for Repeated {
    fn chunk(&self, _: usize) -> [u8; N] {
        [self.0; N]
    }
}

fn both<C: Chunk<2> + Chunk<4>>(c: &C) -> (u32, u32) {
    (<C as Chunk<2>>::sum(c, 3), <C as Chunk<4>>::sum(c, 3))
}

fn shown<const N: usize, C>(c: C) -> String
where
    C: Chunk<N>,
    [u8; N]: Debug,
{
    format!("{:?} of {}", c.chunk(1), c.bytes_in_all(10))
}

struct Bits<const N: u32>(u64);

impl<const N: u32> Iterator for Bits<N> {
    type Item = u64;
    fn next(&mut self) -> Option<u64> {
        if self.0 == 0 {
            return None;
        }
        let low = self.0 & ((1 << N) - 1);
        self.0 >>= N;
        Some(low)
    }
}

fn main() {
    println!(
        "{} {} {}",
        [1, 2, 3].wide(),
        ["a"].twice(),
        <[u8; 7]>::WIDTH
    );
    let door = Door::<true>;
    print!("{} {} ", door.state(), door.greeting());
    let door = door.shut();
    println!(
        "{} {} {}",
        door.state(),
        door.greeting(),
        door.open().state()
    );
    println!("{:?}", both(&Count));
    println!("{} {}", shown::<3, _>(Repeated(5)), shown::<4, _>(Count));
    let two: [u8; 2] = Count.chunk(8);
    println!("{:?}", two);
    println!(
        "{:?} {:?}",
        Bits::<4>(0xabc).collect::<Vec<_>>(),
        Bits::<1>(5).map(|b| b + 1).max()
    );
}
