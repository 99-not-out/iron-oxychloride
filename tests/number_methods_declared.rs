// Every method, function and constant that an integer has here, of each of
// the twelve types, at the ends of the type and near nought; and called by
// its path, and handed over as a value.

macro_rules! every_integer {
    ($($int:ident)*) => { $(
        fn $int() {
            println!("{}: {} {} {}", stringify!($int), $int::MIN, $int::MAX, $int::BITS);
            let samples: [$int; 7] = [$int::MIN, $int::MIN + 1, 0, 1, 7, $int::MAX - 1, $int::MAX];
            for a in samples {
                println!(
                    "  {}: {:?} {:?} {} {} {} {} {} {}",
                    a,
                    a.checked_neg(),
                    a.checked_pow(2),
                    a.wrapping_neg(),
                    a.wrapping_pow(3),
                    a.saturating_pow(3),
                    a.swap_bytes(),
                    a.reverse_bits(),
                    a.rotate_left(3)
                );
                println!(
                    "    {} {} {} {} {} {} {} {} {}",
                    a.rotate_right(3),
                    a.wrapping_shl(9),
                    a.wrapping_shr(2),
                    a.count_ones(),
                    a.count_zeros(),
                    a.leading_zeros(),
                    a.trailing_zeros(),
                    a.leading_ones(),
                    a.trailing_ones()
                );
                if a > 0 {
                    println!("    {} {} {}", a.ilog2(), a.ilog10(), a.isqrt());
                }
                println!("    {:?} {:?} {:?}", a.to_be_bytes(), a.to_le_bytes(), a.to_ne_bytes() == a.to_le_bytes());
                println!(
                    "    {} {}",
                    $int::from_be_bytes(a.to_be_bytes()) == a,
                    $int::from_le_bytes(a.to_le_bytes()) == $int::from_ne_bytes(a.to_ne_bytes())
                );
                for b in samples {
                    println!(
                        "    {} {} {} {:?} {:?} {:?}",
                        a.wrapping_add(b),
                        a.wrapping_sub(b),
                        a.wrapping_mul(b),
                        a.checked_add(b),
                        a.checked_sub(b),
                        a.checked_mul(b)
                    );
                    println!(
                        "      {:?} {:?} {} {} {} {:?} {:?} {:?}",
                        a.checked_div(b),
                        a.checked_rem(b),
                        a.saturating_add(b),
                        a.saturating_sub(b),
                        a.saturating_mul(b),
                        a.overflowing_add(b),
                        a.overflowing_sub(b),
                        a.overflowing_mul(b)
                    );
                    println!("      {} {} {}", a.abs_diff(b), a.midpoint(b), a.min(b).max(1).clamp(0, 9));
                    if a.checked_div(b).is_some() {
                        println!("      {} {}", a.rem_euclid(b), a.div_euclid(b));
                    }
                }
            }
            println!("  {:?} {:?}", $int::from_str_radix("101", 2), $int::from_str_radix("9z", 36).is_err());
            let ten: $int = 10;
            println!("  {} {}", ten.pow(2), $int::pow(3, 4));
        }
    )* };
}

every_integer!(i8 i16 i32 i64 i128 isize u8 u16 u32 u64 u128 usize);

macro_rules! every_signed {
    ($($int:ident)*) => { $(
        for a in [$int::MIN, -7, -1, 0, 5, $int::MAX] {
            println!(
                "{} {}: {:?} {} {} {} {} {}",
                stringify!($int),
                a,
                a.checked_abs(),
                a.wrapping_abs(),
                a.unsigned_abs(),
                a.signum(),
                a.is_positive(),
                a.is_negative()
            );
            if a != $int::MIN {
                println!("  {}", a.abs());
            }
        }
    )* };
}

macro_rules! every_unsigned {
    ($($int:ident)*) => { $(
        for a in [0, 1, 6, 64, $int::MAX] {
            println!(
                "{} {}: {} {} {}",
                stringify!($int),
                a,
                a.is_power_of_two(),
                a.is_multiple_of(3),
                a.is_multiple_of(0)
            );
        }
        println!("  {} {}", (5 as $int).next_power_of_two(), (64 as $int).next_power_of_two());
    )* };
}

fn by_their_paths_and_as_values() {
    let depths = [3i32, -4, 12, -20];
    let far: Vec<i32> = depths.iter().copied().map(i32::abs).collect();
    println!("{:?} {}", far, i32::abs_diff(-3, 9));
    println!("{}", depths.iter().copied().fold(0, i32::wrapping_add));
    println!("{:?}", depths.iter().copied().reduce(i32::saturating_sub));
    let sides: Vec<u32> = depths.iter().map(|d| d.unsigned_abs()).collect();
    println!("{:?} {:?}", sides, sides.iter().copied().map(u32::count_ones).collect::<Vec<_>>());
    println!("{}", sides.iter().copied().filter(|s| u32::is_power_of_two(*s)).count());
    let step: fn(u8, u8) -> Option<u8> = u8::checked_add;
    println!("{:?} {:?}", step(250, 5), step(250, 6));
    let read: fn(&str, u32) -> Result<i64, std::num::ParseIntError> = i64::from_str_radix;
    println!("{:?} {:?}", read("-ff", 16), read("", 10));
    let bytes: Vec<[u8; 2]> = [258u16, 3].iter().copied().map(u16::to_be_bytes).collect();
    println!("{:?} {:?}", bytes, bytes.iter().copied().map(u16::from_be_bytes).collect::<Vec<_>>());
}

// (what the number is comes to light only after the call)
fn settled_by_what_comes_after(marks: &[u64]) -> u64 {
    let mut most = 0;
    for mark in marks {
        most = mark.wrapping_mul(1 << 40).max(most);
    }
    most
}

fn through_references() {
    let tide = 1000u16;
    let seen = &tide;
    let twice = &seen;
    println!("{} {} {:?}", seen.count_ones(), twice.leading_zeros(), seen.checked_mul(66));
    let mut ebb = -8i8;
    let hand = &mut ebb;
    *hand = hand.wrapping_sub(125);
    println!("{} {}", hand.signum(), ebb);
}

fn main() {
    i8();
    i16();
    i32();
    i64();
    i128();
    isize();
    u8();
    u16();
    u32();
    u64();
    u128();
    usize();
    every_signed!(i8 i16 i32 i64 i128 isize);
    every_unsigned!(u8 u16 u32 u64 u128 usize);
    by_their_paths_and_as_values();
    println!("{}", settled_by_what_comes_after(&[3, 9, 4]));
    through_references();
}
