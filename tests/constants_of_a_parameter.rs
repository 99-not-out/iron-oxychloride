// Constants of an impl that depend on its parameters, and constants of a type where a length is.

struct Table<const SLOTS: usize> {
    slots: [u32; SLOTS],
}

impl<const SLOTS: usize> Table<SLOTS> {
    const MASK: usize = SLOTS - 1;
    const EMPTY: [u32; SLOTS] = [u32::MAX; SLOTS];
    const NAME: &'static str = if SLOTS > 4 { "large" } else { "small" };
    const TWO: usize = Self::MASK * 2;

    fn new() -> Self {
        Table { slots: Self::EMPTY }
    }

    fn put(&mut self, n: u32) -> usize {
        let at = n as usize & Self::MASK;
        self.slots[at] = n;
        at
    }
}

struct Pair<A, B>(A, B);

impl<A: Default, B> Pair<A, B> {
    const BYTES: usize = std::mem::size_of::<A>() + std::mem::size_of::<B>();
    const NONE: Option<A> = None;

    fn bytes(&self) -> usize {
        Self::BYTES
    }
}

struct Header {
    bytes: [u8; Self::SIZE],
}

impl Header {
    const FIELDS: usize = 3;
    const SIZE: usize = Self::FIELDS * 2;

    fn new() -> Self {
        Header {
            bytes: [1; Self::SIZE],
        }
    }

    fn sum(bytes: &[u8; Header::SIZE]) -> u8 {
        bytes.iter().sum()
    }
}

struct Kind<T>(T);

impl Kind<u8> {
    const LEN: usize = 2;
}

impl Kind<u16> {
    const LEN: usize = 5;
}

trait Sized2 {
    const LEN: usize;
}

impl Sized2 for bool {
    const LEN: usize = 4;
}

const STEPS: [i32; Header::FIELDS] = [1, 10, 100];

fn main() {
    let mut t = Table::<8>::new();
    println!("{} {}", t.put(13), t.put(16));
    println!(
        "{:?}",
        t.slots
            .iter()
            .filter(|&&n| n != u32::MAX)
            .collect::<Vec<_>>()
    );
    println!(
        "{} {} {}",
        Table::<8>::MASK,
        Table::<4>::MASK,
        Table::<4>::TWO
    );
    println!(
        "{} {} {:?}",
        Table::<8>::NAME,
        Table::<2>::NAME,
        Table::<2>::EMPTY
    );
    println!("{} {}", Pair(1u8, 2u32).bytes(), Pair::<u64, u64>::BYTES);
    println!("{:?} {:?}", Pair::<u8, ()>::NONE, Pair::<String, ()>::NONE);
    let h = Header::new();
    println!("{} {}", h.bytes.len(), Header::sum(&h.bytes));
    println!("{:?} {:?}", [0; Kind::<u8>::LEN], [0; Kind::<u16>::LEN]);
    println!(
        "{:?} {}",
        ['x'; <bool as Sized2>::LEN],
        STEPS.iter().sum::<i32>()
    );
    println!("{}", Table::<{ Header::SIZE + 2 }>::MASK);
}
