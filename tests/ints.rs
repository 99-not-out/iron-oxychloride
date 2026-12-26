// Integer semantics: widths, casts, wrapping, shifts, division, bit tricks.
fn popcount(mut x: u64) -> u32 {
    let mut n = 0;
    while x != 0 {
        x &= x - 1;
        n += 1;
    }
    n
}

fn gcd(a: u64, b: u64) -> u64 {
    if b == 0 { a } else { gcd(b, a % b) }
}

fn pow_mod(mut base: u64, mut exp: u64, modulus: u64) -> u64 {
    let mut result = 1u64;
    base %= modulus;
    while exp > 0 {
        if exp & 1 == 1 {
            result = (result as u128 * base as u128 % modulus as u128) as u64;
        }
        base = (base as u128 * base as u128 % modulus as u128) as u64;
        exp >>= 1;
    }
    result
}

fn hash(text: &str) -> u32 {
    let mut h: u32 = 2166136261;
    for b in text.bytes() {
        h ^= b as u32;
        h = h.wrapping_mul(16777619);
    }
    h
}

fn xorshift(state: &mut u64) -> u64 {
    let mut x = *state;
    x ^= x << 13;
    x ^= x >> 7;
    x ^= x << 17;
    *state = x;
    x
}

fn main() {
    println!("{} {} {}", 7 / 2, -7 / 2, 7 / -2);
    println!("{} {} {}", 7 % 3, -7 % 3, 7 % -3);
    println!("{} {}", (-7i32).rem_euclid(3), (-7i32).div_euclid(3));
    println!("{} {} {}", 300i32 as u8, -1i32 as u8, -1i64 as u32);
    println!("{} {} {}", 200u8 as i8, 65535u16 as i16, 3_000_000_000u32 as i32);
    println!("{} {} {}", -1i8 as i64, -1i8 as u64, 255u8 as i64);
    println!("{} {} {}", 3.99f64 as i32, -3.99f64 as i32, 1e20f64 as i32);
    println!("{} {} {}", -1.5f64 as u8, 300.7f64 as u8, f64::NAN as i32);
    println!("{} {}", i32::MAX as f32, u64::MAX as f64);
    println!("{} {} {}", 'A' as u8, 97u8 as char, 'é' as u32);
    println!("{} {} {}", true as i32, false as u8, 1u8 << 7);
    println!("{} {} {}", 1u32 << 31, -8i32 >> 1, 0xF0u8 >> 4);
    println!("{} {} {}", !0u8, !5i32, 6 ^ 3);
    println!("{} {} {}", 0b1010 & 0b0110, 0b1010 | 0b0110, 0o17);
    println!("{} {} {}", u8::MAX, i8::MIN, i16::MAX);
    println!("{} {}", i64::MIN, u64::MAX);
    println!("{} {}", i128::MAX, u128::MAX);
    println!("{} {} {}", 250u8.wrapping_add(10), 5u8.wrapping_sub(10), 200u8.wrapping_mul(3));
    println!("{:?} {:?} {:?}", 250u8.checked_add(10), 250u8.checked_add(5), 5u8.checked_sub(10));
    println!("{} {} {}", 250u8.saturating_add(10), 5u8.saturating_sub(10), (-100i8).saturating_sub(100));
    println!("{:?} {:?}", 250u8.overflowing_add(10), 100i8.overflowing_add(27));
    println!("{} {} {}", 2i32.pow(10), 3u64.pow(40), (-2i32).pow(3));
    println!("{} {} {}", (-5i32).abs(), 5i32.signum(), (-5i32).signum());
    println!("{} {} {}", 0u32.leading_zeros(), 1u32.leading_zeros(), 0x80u8.trailing_zeros());
    println!("{} {} {}", 0xFFu8.count_ones(), 0b1011u16.count_zeros(), popcount(u64::MAX));
    println!("{} {}", 0x12345678u32.rotate_left(8), 0x12345678u32.swap_bytes());
    println!("{} {} {}", 17u32.min(4), 17u32.max(4), 17i32.clamp(0, 10));
    println!("{} {}", gcd(1071, 462), gcd(u64::MAX, 1 << 32));
    println!("{} {}", pow_mod(2, 1_000_000, 1_000_000_007), pow_mod(3, u64::MAX, 998_244_353));
    println!("{} {} {}", hash(""), hash("a"), hash("clrust"));
    let mut state = 88172645463325252u64;
    let draws: Vec<u64> = (0..3).map(|_| xorshift(&mut state) % 1000).collect();
    println!("{:?}", draws);
    let big: u128 = (1..=30).map(|n| n as u128).product();
    println!("{}", big);
    let mut acc = 0i64;
    for i in (0..20).rev().step_by(3) {
        acc = acc * 31 + i;
    }
    println!("{}", acc);
    println!("{} {}", usize::MAX == u64::MAX as usize, isize::MIN);
    println!("{} {}", u32::from_str_radix("ff", 16).unwrap(), i64::from_str_radix("-1010", 2).unwrap());
    println!("{} {} {}", 10i32.is_positive(), 0i32.is_negative(), 16u32.is_power_of_two());
    println!("{} {}", 1_000_000i32.to_string().len(), (1u64 << 40).to_string());

    // an integer from a narrower one, and from a bool
    let lamps = [true, false, true, true];
    let lit: usize = lamps.iter().map(|&on| usize::from(on)).sum();
    let wide: Vec<u64> = [3u8, 250].iter().map(|&small| u64::from(small)).collect();
    let widened: Vec<i64> = vec![-4i32, 9].into_iter().map(i64::from).collect();
    println!("{lit} {} {} {wide:?} {widened:?}", u8::from(lit > 2), i32::from(false) - 1);
}
