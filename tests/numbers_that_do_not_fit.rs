// What the functions of a number do where what comes of it does not fit, and
// what else a number can be asked.

fn main() {
    // ---- one of the other sign
    println!(
        "{:?} {:?}",
        5u8.checked_add_signed(-6),
        5u8.checked_add_signed(-5)
    );
    println!(
        "{:?} {:?}",
        250u8.checked_sub_signed(-6),
        250u8.checked_sub_signed(-5)
    );
    println!(
        "{} {}",
        5usize.wrapping_add_signed(-6),
        3u32.wrapping_sub_signed(4)
    );
    println!(
        "{} {}",
        5u16.saturating_add_signed(-6),
        u16::MAX.saturating_add_signed(6)
    );
    println!(
        "{} {}",
        5u16.saturating_sub_signed(6),
        u16::MAX.saturating_sub_signed(-6)
    );
    println!(
        "{:?} {:?}",
        5u8.overflowing_add_signed(-6),
        5u8.overflowing_sub_signed(2)
    );
    println!(
        "{:?} {:?}",
        100i8.checked_add_unsigned(27),
        100i8.checked_add_unsigned(28)
    );
    println!(
        "{:?} {:?}",
        (-100i8).checked_sub_unsigned(28),
        (-100i8).checked_sub_unsigned(29)
    );
    println!(
        "{} {}",
        100i8.wrapping_add_unsigned(100),
        (-100i8).wrapping_sub_unsigned(100)
    );
    println!(
        "{} {}",
        100i8.saturating_add_unsigned(100),
        (-100i8).saturating_sub_unsigned(100)
    );
    println!(
        "{:?} {:?}",
        100i8.overflowing_add_unsigned(255),
        (-1i64).overflowing_sub_unsigned(1)
    );
    println!("{} {}", 255u8.cast_signed(), (-2i32).cast_unsigned());
    println!(
        "{:?} {:?}",
        10u8.checked_signed_diff(12),
        200u8.checked_signed_diff(1)
    );

    // ---- quotients: the least of a signed type by -1 is what does not fit
    println!("{} {}", i8::MIN.wrapping_div(-1), 7i8.wrapping_div(-2));
    println!("{} {}", i8::MIN.wrapping_rem(-1), (-7i8).wrapping_rem(4));
    println!(
        "{} {}",
        i8::MIN.wrapping_div_euclid(-1),
        (-7i8).wrapping_div_euclid(4)
    );
    println!(
        "{} {}",
        i8::MIN.wrapping_rem_euclid(-1),
        (-7i8).wrapping_rem_euclid(4)
    );
    println!(
        "{:?} {:?}",
        i32::MIN.overflowing_div(-1),
        9u32.overflowing_div(4)
    );
    println!(
        "{:?} {:?}",
        i32::MIN.overflowing_rem(-1),
        9u32.overflowing_rem(4)
    );
    println!(
        "{:?} {:?}",
        i32::MIN.overflowing_div_euclid(-1),
        (-9i32).overflowing_rem_euclid(4)
    );
    println!(
        "{:?} {:?} {:?}",
        i16::MIN.checked_div_euclid(-1),
        9i16.checked_div_euclid(0),
        (-9i16).checked_div_euclid(4)
    );
    println!(
        "{:?} {:?}",
        9u16.checked_rem_euclid(0),
        (-9i16).checked_rem_euclid(4)
    );
    println!("{} {}", i8::MIN.saturating_div(-1), 9u8.saturating_div(2));
    println!("{} {}", 7u32.div_ceil(2), 8u32.div_ceil(2));
    println!(
        "{} {} {:?}",
        13u8.next_multiple_of(5),
        15u8.next_multiple_of(5),
        251u8.checked_next_multiple_of(10)
    );
    println!(
        "{:?} {:?}",
        13u8.checked_next_multiple_of(0),
        13u64.checked_next_multiple_of(8)
    );

    // ---- without its sign, and with the other
    println!(
        "{:?} {:?}",
        i8::MIN.overflowing_neg(),
        5u8.overflowing_neg()
    );
    println!(
        "{:?} {:?}",
        i8::MIN.overflowing_abs(),
        (-5i8).overflowing_abs()
    );
    println!("{} {}", i8::MIN.saturating_neg(), i8::MIN.saturating_abs());

    // ---- shifts, by more places than there are
    println!(
        "{:?} {:?} {:?}",
        1u8.checked_shl(7),
        1u8.checked_shl(8),
        (-128i8).checked_shr(7)
    );
    println!(
        "{:?} {:?}",
        3u8.overflowing_shl(9),
        128u8.overflowing_shr(8)
    );
    println!(
        "{} {} {}",
        1u8.unbounded_shl(8),
        255u8.unbounded_shr(9),
        (-5i32).unbounded_shr(40)
    );
    println!("{} {}", 200u8.unbounded_shl(1), (-128i8).unbounded_shr(3));

    // ---- powers, roots and logarithms
    println!("{:?} {:?}", 3u8.overflowing_pow(6), 3u8.overflowing_pow(5));
    println!(
        "{} {} {}",
        1000u32.ilog(10),
        1023u32.ilog(2),
        124i32.ilog(5)
    );
    println!(
        "{:?} {:?} {:?}",
        0u32.checked_ilog(10),
        9u32.checked_ilog(1),
        81u64.checked_ilog(3)
    );
    println!(
        "{:?} {:?} {:?}",
        0u32.checked_ilog2(),
        33u32.checked_ilog2(),
        (-1i32).checked_ilog10()
    );
    println!("{:?} {:?}", (-1i32).checked_isqrt(), 17i32.checked_isqrt());
    println!(
        "{:?} {:?} {:?}",
        0u8.checked_next_power_of_two(),
        129u8.checked_next_power_of_two(),
        100u8.checked_next_power_of_two()
    );

    // ---- what panics wherever it does not fit
    println!(
        "{} {} {}",
        5u8.strict_add(6),
        5i8.strict_sub(6),
        5i64.strict_mul(6)
    );
    println!(
        "{} {} {}",
        5i8.strict_neg(),
        2u8.strict_pow(7),
        (-5i8).strict_abs()
    );
    println!(
        "{} {} {} {}",
        9i8.strict_div(2),
        9i8.strict_rem(2),
        1u8.strict_shl(3),
        8u8.strict_shr(3)
    );
    for over in [
        || {
            255u8.strict_add(1);
        },
        || {
            i8::MIN.strict_sub(1);
        },
        || {
            16u8.strict_mul(16);
        },
        || {
            i8::MIN.strict_neg();
        },
        || {
            2u8.strict_pow(8);
        },
        || {
            i8::MIN.strict_div(-1);
        },
        || {
            1u8.strict_shl(8);
        },
        || {
            1u8.strict_shr(8);
        },
        || {
            1u8.strict_add_signed(-2);
        },
        || {
            1u8.div_ceil(0);
        },
        || {
            0u8.ilog(10);
        },
        || {
            5u8.ilog(1);
        },
    ] {
        println!("{}", said_by(over));
    }

    // ---- wide sums, a word at a time
    let (low, carried) = u64::MAX.carrying_add(1, false);
    println!("{low} {carried} {:?}", 7u64.carrying_add(1, carried));
    println!(
        "{:?} {:?}",
        0u8.borrowing_sub(0, true),
        5u8.borrowing_sub(3, true)
    );
    println!(
        "{:?} {:?}",
        200u8.carrying_mul(200, 100),
        u64::MAX.carrying_mul_add(u64::MAX, u64::MAX, u64::MAX)
    );

    // ---- its bits and its bytes
    println!(
        "{:?} {:?} {:?}",
        0u8.highest_one(),
        40u8.highest_one(),
        40u8.lowest_one()
    );
    println!("{:x} {:x}", 0x1234u16.to_be(), 0x1234u16.to_le());
    println!(
        "{:x} {:x}",
        u32::from_be(0x12345678),
        u32::from_le(0x12345678)
    );
    println!("{} {}", i16::max_value(), i16::min_value());

    // ---- floats
    println!("{:?} {:?}", 1.5f64.to_be_bytes(), 1.5f32.to_le_bytes());
    println!(
        "{} {}",
        f64::from_be_bytes([63, 248, 0, 0, 0, 0, 0, 0]),
        f32::from_le_bytes([0, 0, 192, 63])
    );
    println!(
        "{} {} {}",
        2.5f64.round_ties_even(),
        3.5f64.round_ties_even(),
        (-0.5f64).round_ties_even()
    );
    println!(
        "{} {} {}",
        2.6f64.round_ties_even(),
        (-2.5f32).round_ties_even(),
        1e300f64.round_ties_even()
    );
    println!(
        "{:?} {:?} {:?}",
        1.0f64.next_up(),
        1.0f32.next_down(),
        0.0f64.next_up()
    );
    println!("{:?} {:?}", f64::MAX.next_up(), (-1.0f64).next_up());
    println!(
        "{} {} {}",
        1.0f64.is_normal(),
        1e-310f64.is_normal(),
        1e-310f64.is_subnormal()
    );
    for x in [0.0, -1.5, 1e-310, f64::INFINITY, f64::NAN] {
        print!("{:?} ", x.classify());
    }
    println!();
    match 2.0f32.classify() {
        std::num::FpCategory::Normal => println!("as most are"),
        other => println!("{other:?}"),
    }

    // ---- a bool
    let mut on = true;
    on.toggle();
    println!("{on} {:?} {:?}", on.ok_or("off"), true.ok_or_else(|| "off"));
}

fn said_by(over: fn()) -> String {
    let panicked = std::panic::catch_unwind(over).unwrap_err();
    match panicked.downcast_ref::<&str>() {
        Some(text) => text.to_string(),
        None => panicked.downcast_ref::<String>().unwrap().clone(),
    }
}
