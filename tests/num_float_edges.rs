// The methods of f64 and f32 where they are hardest to get right: at nought and
// its negative, at the halves that rounding turns on, at the ends of what each
// function has an answer for, at the largest and smallest numbers of the type, at
// the infinities and at NaN. Every answer is printed.

use std::cmp::Ordering;
use std::panic::catch_unwind;

trait Shown {
    fn shown(&self) -> String;
}

// As short as it can be written and still be told from its neighbours; the very
// large and the very small with an exponent.
impl Shown for f64 {
    fn shown(&self) -> String {
        let size = self.abs();
        if self.is_finite() && *self != 0.0 && (size < 1e-4 || size >= 1e16) {
            format!("{:e}", self)
        } else {
            format!("{}", self)
        }
    }
}

impl Shown for f32 {
    fn shown(&self) -> String {
        let size = self.abs();
        if self.is_finite() && *self != 0.0 && (size < 1e-4 || size >= 1e16) {
            format!("{:e}", self)
        } else {
            format!("{}", self)
        }
    }
}

impl Shown for bool {
    fn shown(&self) -> String {
        String::from(if *self { "yes" } else { "no" })
    }
}

impl Shown for u64 {
    fn shown(&self) -> String {
        format!("{:x}", self)
    }
}

impl Shown for u32 {
    fn shown(&self) -> String {
        format!("{:x}", self)
    }
}

impl Shown for Ordering {
    fn shown(&self) -> String {
        String::from(match self {
            Ordering::Less => "<",
            Ordering::Equal => "=",
            Ordering::Greater => ">",
        })
    }
}

// A line for each method named: what it makes of each of the numbers.
macro_rules! alone {
    ($numbers:expr, $($method:ident),+) => {
        $(
            let made: Vec<String> = $numbers.iter().map(|x| x.$method().shown()).collect();
            println!("{}: {}", stringify!($method), made.join(" "));
        )+
    };
}

// And for each method that takes another number, a line for each of the numbers:
// what it makes of that one with each of them.
macro_rules! paired {
    ($numbers:expr, $($method:ident),+) => {
        $(
            for a in $numbers.iter() {
                let made: Vec<String> = $numbers.iter().map(|b| a.$method(*b).shown()).collect();
                println!("{} {}: {}", a.shown(), stringify!($method), made.join(" "));
            }
        )+
    };
}

// The smaller and the larger of each pair. Of a nought and a negative nought Rust
// lets either be given, so those are not printed.
macro_rules! ends_of_pairs {
    ($numbers:expr) => {
        for a in $numbers.iter() {
            let mut smaller = Vec::new();
            let mut larger = Vec::new();
            for b in $numbers.iter() {
                if *a == 0.0 && *b == 0.0 && a.is_sign_negative() != b.is_sign_negative() {
                    smaller.push(String::from("either"));
                    larger.push(String::from("either"));
                } else {
                    smaller.push(a.min(*b).shown());
                    larger.push(a.max(*b).shown());
                }
            }
            println!("{} min: {}", a.shown(), smaller.join(" "));
            println!("{} max: {}", a.shown(), larger.join(" "));
        }
    };
}

macro_rules! the_rest {
    ($numbers:expr, $powers:expr, $fences:expr, $kind:ident) => {
        for a in $numbers.iter() {
            let ordered: Vec<String> = $numbers.iter().map(|b| a.total_cmp(b).shown()).collect();
            println!("{} total_cmp: {}", a.shown(), ordered.join(" "));
        }
        for a in $numbers.iter() {
            let raised: Vec<String> = $powers.iter().map(|n| a.powi(*n).shown()).collect();
            println!("{} powi: {}", a.shown(), raised.join(" "));
        }
        // a.mul_add(b, c) is a * b + c, rounded once
        for c in [-1.0, 0.1, $kind::INFINITY] {
            for a in $numbers.iter() {
                let fused: Vec<String> = $numbers.iter().map(|b| a.mul_add(*b, c).shown()).collect();
                println!("{} mul_add {}: {}", a.shown(), c.shown(), fused.join(" "));
            }
        }
        for (low, high) in $fences {
            let kept: Vec<String> = $numbers.iter().map(|x| x.clamp(low, high).shown()).collect();
            println!("clamp {} {}: {}", low.shown(), high.shown(), kept.join(" "));
        }
    };
}

fn doubles() {
    let halves = [
        0.0,
        -0.0,
        0.25,
        0.5,
        -0.5,
        0.75,
        1.0,
        -1.0,
        1.5,
        -1.5,
        2.5,
        -2.5,
        3.7,
        -3.7,
        0.49999999999999994,
        -0.49999999999999994,
        0.5000000000000001,
        4503599627370495.5,
        -4503599627370495.5,
        4503599627370497.0,
        9007199254740991.0,
        1e300,
        f64::MAX,
        f64::MIN,
        f64::MIN_POSITIVE,
        5e-324,
        f64::INFINITY,
        f64::NEG_INFINITY,
        f64::NAN,
        -f64::NAN,
    ];
    alone!(halves, floor, ceil, round, trunc, fract, abs, signum, recip, sqrt, cbrt);
    alone!(halves, is_nan, is_infinite, is_finite, is_sign_negative, is_sign_positive);
    let bits: Vec<String> = halves.iter().filter(|x| !x.is_nan()).map(|x| x.to_bits().shown()).collect();
    println!("to_bits: {}", bits.join(" "));

    let reach = [
        0.0,
        -0.0,
        1.0,
        -1.0,
        0.5,
        -0.5,
        2.0,
        -2.0,
        0.1,
        10.0,
        1000.0,
        1e-10,
        0.7853981633974483,
        1.5707963267948966,
        3.141592653589793,
        30.0,
        709.0,
        710.0,
        -745.0,
        -746.0,
        1e10,
        1e300,
        f64::MAX,
        f64::MIN_POSITIVE,
        5e-324,
        f64::INFINITY,
        f64::NEG_INFINITY,
        f64::NAN,
        -f64::NAN,
    ];
    alone!(reach, sin, cos, tan, asin, acos, atan, sinh, cosh, tanh, asinh, acosh, atanh);
    alone!(reach, exp, exp2, exp_m1, ln, log2, log10, ln_1p, to_degrees, to_radians);
    let both: Vec<String> = reach
        .iter()
        .map(|x| {
            let (rise, run) = x.sin_cos();
            format!("{}/{}", rise.shown(), run.shown())
        })
        .collect();
    println!("sin_cos: {}", both.join(" "));
    // the whole powers of ten and of two, which are what counting digits and bits leans on
    let tens: Vec<String> = (0..23).map(|n| 10f64.powi(n).log10().shown()).collect();
    println!("log10 of tens: {}", tens.join(" "));
    let twos: Vec<String> = (0..64).map(|n| ((1u64 << n) as f64).log2().shown()).collect();
    println!("log2 of twos: {}", twos.join(" "));
    let digits: Vec<u32> = [9u64, 10, 99, 100, 999, 1000, 1001, 999999, 1000000, 1000000000000000]
        .iter()
        .map(|n| (*n as f64).log10().floor() as u32 + 1)
        .collect();
    println!("digits: {:?}", digits);

    let pairs = [
        0.0,
        -0.0,
        1.0,
        -1.0,
        0.3,
        -7.5,
        1e200,
        1e-200,
        f64::INFINITY,
        f64::NEG_INFINITY,
        f64::NAN,
    ];
    ends_of_pairs!(pairs);
    paired!(pairs, copysign, hypot, atan2, powf, log, rem_euclid, div_euclid, midpoint);
    let powers = [0, 1, 2, 3, -1, -2, 7, 10, 100, -100, 1000, i32::MAX, i32::MIN];
    let fences = [(0.0, 1.0), (-0.0, 0.0), (-7.5, -7.5), (f64::NEG_INFINITY, f64::INFINITY), (1e200, f64::MAX)];
    the_rest!(pairs, powers, fences, f64);
    let folded = [3.5, 1.25, 9.0].iter().cloned().fold(f64::NAN, f64::min);
    println!("the least of three: {}", folded);
}

fn singles() {
    let halves = [
        0.0f32,
        -0.0,
        0.25,
        0.5,
        -0.5,
        0.75,
        1.0,
        -1.0,
        1.5,
        -1.5,
        2.5,
        -2.5,
        3.7,
        -3.7,
        0.49999997,
        -0.49999997,
        0.50000006,
        8388607.5,
        -8388607.5,
        8388609.0,
        16777215.0,
        1e30,
        f32::MAX,
        f32::MIN,
        f32::MIN_POSITIVE,
        1e-45,
        f32::INFINITY,
        f32::NEG_INFINITY,
        f32::NAN,
        -f32::NAN,
    ];
    alone!(halves, floor, ceil, round, trunc, fract, abs, signum, recip, sqrt, cbrt);
    alone!(halves, is_nan, is_infinite, is_finite, is_sign_negative, is_sign_positive);
    let bits: Vec<String> = halves.iter().filter(|x| !x.is_nan()).map(|x| x.to_bits().shown()).collect();
    println!("to_bits: {}", bits.join(" "));

    let reach = [
        0.0f32,
        -0.0,
        1.0,
        -1.0,
        0.5,
        -0.5,
        2.0,
        -2.0,
        0.1,
        10.0,
        1000.0,
        1e-10,
        0.7853982,
        1.5707964,
        3.1415927,
        30.0,
        88.0,
        89.0,
        -103.0,
        -104.0,
        1e10,
        1e30,
        f32::MAX,
        f32::MIN_POSITIVE,
        1e-45,
        f32::INFINITY,
        f32::NEG_INFINITY,
        f32::NAN,
        -f32::NAN,
    ];
    alone!(reach, sin, cos, tan, asin, acos, atan, sinh, cosh, tanh, asinh, acosh, atanh);
    alone!(reach, exp, exp2, exp_m1, ln, log2, log10, ln_1p, to_degrees, to_radians);
    let both: Vec<String> = reach
        .iter()
        .map(|x| {
            let (rise, run) = x.sin_cos();
            format!("{}/{}", rise.shown(), run.shown())
        })
        .collect();
    println!("sin_cos: {}", both.join(" "));
    let tens: Vec<String> = (0..11).map(|n| 10f32.powi(n).log10().shown()).collect();
    println!("log10 of tens: {}", tens.join(" "));
    let twos: Vec<String> = (0..32).map(|n| ((1u32 << n) as f32).log2().shown()).collect();
    println!("log2 of twos: {}", twos.join(" "));

    let pairs = [
        0.0f32,
        -0.0,
        1.0,
        -1.0,
        0.1,
        -7.5,
        1e30,
        1e-30,
        f32::INFINITY,
        f32::NEG_INFINITY,
        f32::NAN,
    ];
    ends_of_pairs!(pairs);
    paired!(pairs, copysign, hypot, atan2, powf, log, rem_euclid, div_euclid, midpoint);
    let powers = [0, 1, 2, 3, -1, -2, 7, 10, 100, -100, 1000, i32::MAX, i32::MIN];
    let fences = [(0.0f32, 1.0f32), (-0.0, 0.0), (-7.5, -7.5), (f32::NEG_INFINITY, f32::INFINITY), (1e30, f32::MAX)];
    the_rest!(pairs, powers, fences, f32);
    let folded = [3.5f32, 1.25, 9.0].iter().cloned().fold(f32::NAN, f32::max);
    println!("the most of three: {}", folded);
}

// `clamp` will not have its fences the wrong way round, nor a fence that is NaN.
fn fenced() {
    let tried = [
        catch_unwind(|| 3.0f64.clamp(5.0, 1.0)).is_err(),
        catch_unwind(|| 3.0f64.clamp(f64::NAN, 1.0)).is_err(),
        catch_unwind(|| 3.0f64.clamp(0.25, f64::NAN)).is_err(),
        catch_unwind(|| f64::NAN.clamp(2.0, 2.0)).is_err(),
        catch_unwind(|| 3.0f32.clamp(5.5, 1.5)).is_err(),
        catch_unwind(|| 3.0f32.clamp(f32::NAN, 0.125)).is_err(),
        catch_unwind(|| 3.0f32.clamp(1e20, f32::NAN)).is_err(),
        catch_unwind(|| f32::NAN.clamp(-0.0, 0.0)).is_err(),
    ];
    println!("refused: {:?}", tried);
}

// The last digit of a cube root is not the same on every system: what 4,000 of
// them come to says whether it is this one's.
fn cube_roots() {
    let (mut seed, mut wide, mut narrow) = (0x2545_F491_4F6C_DD1Du64, 0u64, 0u64);
    for turn in 0..4000 {
        seed ^= seed << 13;
        seed ^= seed >> 7;
        seed ^= seed << 17;
        let x = match turn % 3 {
            0 => (seed >> 40) as f64 / 64.0,
            1 => -((seed >> 12) as f64) * 1e-300,
            _ => f64::from_bits(seed >> 12),
        };
        wide = wide.wrapping_mul(31).wrapping_add(x.cbrt().to_bits());
        narrow = narrow.wrapping_mul(31).wrapping_add((x as f32).cbrt().to_bits() as u64);
    }
    println!("cube roots: {wide:x} {narrow:x}");
}

fn main() {
    println!("f64");
    doubles();
    println!("f32");
    singles();
    fenced();
    cube_roots();
}
