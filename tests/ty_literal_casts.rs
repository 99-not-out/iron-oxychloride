// A literal that is cast is of the type that it is cast to, where it can be
// of that type: `4_000_000_000 as u64` is a u64 from the start, and never an
// i32 that is too big. An integer that is cast to a char is a u8.

const MASK: u64 = 0xFFFF_FFFF_0000 as u64;
static FAR: u64 = 5_000_000_000 as u64;

fn stirred(seed: u32) -> u32 {
    (seed ^ 0x9E37_79B9 as u32).rotate_left(5).wrapping_mul(0x85EB_CA6B as u32)
}

fn main() {
    // too big for an i32, and not one
    let wide = 4_000_000_000 as u64;
    let hex = 0xdead_beef as u32;
    let top = 0x8000_0000_0000_0000 as u64;
    let size = 3_000_000_000 as usize;
    let bracketed = (3_000_000_001) as u64;
    println!("{} {} {} {} {}", wide, hex, top, size, bracketed);
    println!("{} {}", MASK, FAR);

    // with a `!` or a `-` before it
    let all = !0 as u64;
    let low = -3_000_000_000 as i64;
    let most = !0xFF as u16;
    println!("{} {} {}", all, low, most);

    // an integer cast to a char is a u8
    let letter = 65 as char;
    let next = (letter as u8 + 1) as char;
    let pound = 0xA3 as char;
    let chained = 97 as u8 as char;
    println!("{} {} {} {}", letter, next, pound, chained);

    // a float is of the float type it is cast to; other casts are as they were
    let half = 1.5 as f32;
    let third = 1 as f64 / 3 as f64;
    let cut = 2.9 as u8;
    let small = 200 as u8;
    let wrapped = 200 as u8 as i8;
    let from_float = 1e10 as u64;
    println!("{} {:.3} {} {} {} {}", half, third, cut, small, wrapped, from_float);

    // where the cast is a part of something larger
    let sum: u64 = [1u64, 2, 3].iter().map(|n| n * 4_000_000_000 as u64).sum();
    let table = [10u8, 20, 30, 40];
    let limit = if sum > 6_000_000_000 as u64 { table[3 as usize] } else { table[0 as usize] };
    println!("{} {} {}", sum, limit, stirred(7));
}
