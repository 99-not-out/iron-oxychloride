// Whole numbers: what divides what, the middle of two, single bits, and bytes.

struct Clapper(&'static str);

impl Drop for Clapper {
    fn drop(&mut self) {
        println!("the {} falls silent", self.0);
    }
}

fn multiples() {
    let peal: u32 = 5040;
    println!("{} {} {}", peal.is_multiple_of(7), peal.is_multiple_of(11), peal.is_multiple_of(5040));
    // nothing is a multiple of nought but nought
    println!("{} {}", 12u8.is_multiple_of(0), 0u8.is_multiple_of(0));
    println!("{} {}", 0usize.is_multiple_of(9), u64::MAX.is_multiple_of(3));
    let ropes: Vec<usize> = (1usize..=24).filter(|n| n.is_multiple_of(6)).collect();
    println!("{:?}", ropes);
    println!("{} {}", u128::MAX.is_multiple_of(5), u16::is_multiple_of(96, 12));
    let changes = vec![120usize, 720, 5040];
    if !changes.len().is_multiple_of(2) {
        println!("an odd number of changes");
    }
}

fn middles() {
    println!("{} {} {}", 6u8.midpoint(10), 7u8.midpoint(10), 250u8.midpoint(255));
    println!("{} {} {}", (-7i32).midpoint(2), 7i32.midpoint(-2), (-7i32).midpoint(-2));
    println!("{} {}", i32::MAX.midpoint(i32::MAX - 2), i32::MIN.midpoint(i32::MAX));
    println!("{} {}", i64::MIN.midpoint(i64::MIN + 1), u64::MAX.midpoint(1));
    println!("{} {}", i8::midpoint(-128, 127), usize::midpoint(3, 4));
    println!("{} {}", (-1i16).midpoint(0), 1i16.midpoint(0));
    let (low, high) = (40usize, 97usize);
    println!("{}", low.midpoint(high));
}

fn bits() {
    println!(
        "{} {} {}",
        0b0101_1000u8.isolate_lowest_one(),
        0u32.isolate_lowest_one(),
        u64::MAX.isolate_lowest_one()
    );
    println!("{} {}", (-8i32).isolate_lowest_one(), i32::MIN.isolate_lowest_one());
    println!(
        "{} {} {}",
        0b0101_1000u8.isolate_highest_one(),
        0u16.isolate_highest_one(),
        (-1i8).isolate_highest_one()
    );
    println!("{} {} {} {}", 0u32.bit_width(), 1u32.bit_width(), 255u8.bit_width(), u64::MAX.bit_width());
    println!("{} {} {}", (-5i32).unsigned_abs(), i8::MIN.unsigned_abs(), 9i64.unsigned_abs());
    let wide: u32 = i32::MIN.unsigned_abs();
    println!("{}", wide);
}

fn bytes() {
    let weight: u32 = 0x1A2B_3C4D;
    println!("{:?} {:?}", weight.to_be_bytes(), weight.to_le_bytes());
    println!("{:?} {:?}", (-2i16).to_be_bytes(), 7u8.to_ne_bytes());
    println!("{:?}", 0x0102_0304_0506_0708u64.to_le_bytes());
    println!(
        "{:#x} {:#x}",
        u32::from_be_bytes([0x1A, 0x2B, 0x3C, 0x4D]),
        u32::from_le_bytes([0x1A, 0x2B, 0x3C, 0x4D])
    );
    println!("{} {}", i16::from_be_bytes([0xFF, 0xFE]), i8::from_le_bytes([0x80]));
    println!("{}", u64::from_le_bytes(0x0102_0304_0506_0708u64.to_le_bytes()));
    let as_it_lies = 513u16.to_ne_bytes();
    println!("{}", u16::from_ne_bytes(as_it_lies));
    println!("{}", i128::from_be_bytes((-3i128).to_be_bytes()));
    let mut hung = [0u8; 4];
    for (place, byte) in hung.iter_mut().zip(0xCAFE_F00Du32.to_be_bytes()) {
        *place = byte;
    }
    println!("{:?} {}", hung, u32::from_be_bytes(hung) == 0xCAFE_F00D);
}

fn choices() {
    let fair = true;
    println!("{:?} {:?}", fair.then_some("ring"), (!fair).then_some("ring"));
    println!("{:?} {:?}", fair.then(|| 3 + 4), (!fair).then(|| 3 + 4));
    let mut rung = 0;
    let unrung: Option<()> = false.then(|| rung += 1);
    println!("{:?} {}", unrung, rung);
    let rung_now = true.then(|| {
        rung += 2;
        rung
    });
    println!("{:?} {}", rung_now, rung);
    let squares: Vec<u32> = (1..10).filter_map(|n| (n % 3 == 0).then_some(n * n)).collect();
    println!("{:?}", squares);
    // what `then_some` is given is made whether or not it is wanted
    let kept = true.then_some(Clapper("tenor"));
    let lost = false.then_some(Clapper("treble"));
    println!("{} {}", kept.is_some(), lost.is_some());
}

fn main() {
    multiples();
    middles();
    bits();
    bytes();
    choices();
}
