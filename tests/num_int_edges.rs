// The methods of the integers at the ends of each type and beside nought: every
// answer is printed, for the narrowest type, for the one that fills a machine
// word, and for the widest. Where Rust would panic, the answer is asked for only
// where a method that says so has said that there is one: the panics themselves
// are in num_int_panics.

// A line for each method named: what it makes of each of the numbers.
macro_rules! alone {
    ($kind:ident, $numbers:expr, $($method:ident),+) => {
        $(
            let made: Vec<_> = $numbers.iter().map(|&x| x.$method()).collect();
            println!("{} {}: {:?}", stringify!($kind), stringify!($method), made);
        )+
    };
}

// And for each method that takes another number, a line for each number on the
// left: what the method makes of it with each of those on the right.
macro_rules! paired {
    ($kind:ident, $lefts:expr, $rights:expr, $($method:ident),+) => {
        $(
            for &a in $lefts.iter() {
                let made: Vec<_> = $rights.iter().map(|&b| a.$method(b)).collect();
                println!("{} {} {}: {:?}", stringify!($kind), a, stringify!($method), made);
            }
        )+
    };
}

// What both kinds of integer have.
macro_rules! shared {
    ($kind:ident, $numbers:expr, $lefts:expr, $rights:expr) => {
        let width = $kind::BITS;
        alone!($kind, $numbers, count_ones, count_zeros, leading_zeros, trailing_zeros);
        alone!($kind, $numbers, leading_ones, trailing_ones, swap_bytes, reverse_bits);
        alone!($kind, $numbers, checked_neg, wrapping_neg);
        paired!($kind, $lefts, $rights, checked_add, checked_sub, checked_mul, checked_div, checked_rem);
        paired!($kind, $lefts, $rights, wrapping_add, wrapping_sub, wrapping_mul);
        paired!($kind, $lefts, $rights, saturating_add, saturating_sub, saturating_mul);
        paired!($kind, $lefts, $rights, overflowing_add, overflowing_sub, overflowing_mul);
        paired!($kind, $lefts, $rights, abs_diff, midpoint);
        // `/` and `%`, and the two that keep the remainder from going below nought
        for &a in $lefts.iter() {
            let made: Vec<_> = $rights
                .iter()
                .map(|&b| a.checked_div(b).map(|_| (a / b, a % b, a.div_euclid(b), a.rem_euclid(b))))
                .collect();
            println!("{} {} divided: {:?}", stringify!($kind), a, made);
        }
        let powers = [0, 1, 2, 3, width - 2, width - 1, width, 250];
        paired!($kind, $lefts, powers, checked_pow, wrapping_pow, saturating_pow);
        for &a in $lefts.iter() {
            let made: Vec<_> = powers.iter().map(|&n| a.checked_pow(n).map(|_| a.pow(n))).collect();
            println!("{} {} pow: {:?}", stringify!($kind), a, made);
        }
        let turns = [0, 1, width - 1, width, width + 1, 1000];
        paired!($kind, $lefts, turns, wrapping_shl, wrapping_shr, rotate_left, rotate_right);
        // each number kept between one of those on the right and the next of them
        for (&low, &high) in $rights.iter().zip($rights.iter().skip(1)) {
            let kept: Vec<_> = $numbers.iter().map(|&x| x.clamp(low, high)).collect();
            println!("{} clamp {} {}: {:?}", stringify!($kind), low, high, kept);
        }
    };
}

macro_rules! signed {
    ($kind:ident, $name:ident, $numbers:expr, $lefts:expr, $rights:expr) => {
        fn $name() {
            let numbers: Vec<$kind> = $numbers;
            let lefts: Vec<$kind> = $lefts;
            let rights: Vec<$kind> = $rights;
            alone!($kind, numbers, signum, is_positive, is_negative, checked_abs, wrapping_abs, unsigned_abs);
            let sizes: Vec<_> = numbers.iter().map(|&x| x.checked_abs().map(|_| (x.abs(), -x))).collect();
            println!("{} abs and negative: {:?}", stringify!($kind), sizes);
            let roots: Vec<_> = numbers.iter().map(|&x| if x < 0 { None } else { Some(x.isqrt()) }).collect();
            println!("{} isqrt: {:?}", stringify!($kind), roots);
            let logs: Vec<_> = numbers.iter().map(|&x| if x > 0 { Some((x.ilog2(), x.ilog10())) } else { None }).collect();
            println!("{} ilog2 and ilog10: {:?}", stringify!($kind), logs);
            shared!($kind, numbers, lefts, rights);
        }
    };
}

macro_rules! unsigned {
    ($kind:ident, $name:ident, $numbers:expr, $lefts:expr, $rights:expr) => {
        fn $name() {
            let numbers: Vec<$kind> = $numbers;
            let lefts: Vec<$kind> = $lefts;
            let rights: Vec<$kind> = $rights;
            alone!($kind, numbers, is_power_of_two, isqrt);
            let logs: Vec<_> = numbers.iter().map(|&x| if x > 0 { Some((x.ilog2(), x.ilog10())) } else { None }).collect();
            println!("{} ilog2 and ilog10: {:?}", stringify!($kind), logs);
            paired!($kind, lefts, rights, is_multiple_of);
            shared!($kind, numbers, lefts, rights);
        }
    };
}

signed!(
    i8,
    narrow,
    vec![i8::MIN, -127, -100, -7, -1, 0, 1, 7, 99, 100, 126, i8::MAX],
    vec![i8::MIN, -127, -7, -1, 0, 100, i8::MAX],
    vec![i8::MIN, -3, -1, 0, 2, i8::MAX]
);
signed!(
    i64,
    word,
    vec![i64::MIN, -4611686018427387905, -1, 0, 1, 999999999999999999, 3037000500, i64::MAX],
    vec![i64::MIN, -1, 3037000500, i64::MAX],
    vec![i64::MIN, -1, 0, 2, i64::MAX]
);
signed!(
    i128,
    widest,
    vec![i128::MIN, -1, 0, 1, 18446744073709551616, i128::MAX],
    vec![i128::MIN, i128::MAX],
    vec![i128::MIN, -1, 0, 2, i128::MAX]
);

unsigned!(
    u8,
    narrow_unsigned,
    vec![0, 1, 2, 7, 99, 100, 128, 254, u8::MAX],
    vec![0, 1, 100, 128, u8::MAX],
    vec![0, 1, 3, 128, u8::MAX]
);
unsigned!(
    u64,
    word_unsigned,
    vec![0, 1, 4294967296, 4611686018427387904, 9223372036854775808, u64::MAX],
    vec![1, 9223372036854775808, u64::MAX],
    vec![0, 1, 2, u64::MAX]
);
unsigned!(
    u128,
    widest_unsigned,
    vec![0, 1, 18446744073709551616, u128::MAX],
    vec![1, u128::MAX],
    vec![0, 1, 2, u128::MAX]
);

fn main() {
    narrow();
    word();
    widest();
    narrow_unsigned();
    word_unsigned();
    widest_unsigned();
}
