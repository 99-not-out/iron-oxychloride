// Every method, function and constant that a float has here, of both types,
// at the numbers where they are easily got wrong; and called by its path, and
// handed over as a value: `f64::total_cmp` takes two references, as a
// `sort_by` gives them.

use std::cmp::Ordering;

macro_rules! every_float {
    ($($float:ident $bits:ident)*) => { $(
        fn $float() {
            println!("{}: {} {} {:?}", stringify!($float), $float::MIN, $float::MAX, $float::EPSILON);
            println!("  {:?} {} {} {}", $float::MIN_POSITIVE, $float::INFINITY, $float::NEG_INFINITY, $float::NAN);
            println!("  {:?} {}", $float::NAN.to_bits(), $float::from_bits($float::NAN.to_bits()).is_nan());
            let samples: [$float; 9] =
                [0.0, -0.0, 0.5, -1.5, 2.5, 1.0e10, $float::INFINITY, $float::NEG_INFINITY, $float::NAN];
            for a in samples {
                println!(
                    "  {:?}: {:?} {:?} {:?} {:?} {:?} {:?} {:?}",
                    a, a.abs(), a.floor(), a.ceil(), a.trunc(), a.round(), a.signum(), a.recip()
                );
                println!(
                    "    {} {} {} {} {} {:?}",
                    a.is_nan(), a.is_infinite(), a.is_finite(), a.is_sign_negative(), a.is_sign_positive(),
                    $float::from_bits(a.to_bits()).to_bits() == a.to_bits()
                );
                for b in samples {
                    println!(
                        "    {:?} {:?} {:?} {:?}",
                        a.min(b), a.max(b), a.total_cmp(&b), a.copysign(b).to_bits() >> 28
                    );
                }
            }
            let x: $float = 2.25;
            println!("  {:?} {:?} {:?} {:?}", x.sqrt(), x.fract(), x.powi(3), x.powi(-2));
            println!("  {:?} {:?} {:?}", x.powf(0.5), x.clamp(0.0, 1.0), x.mul_add(2.0, 0.5));
            println!("  {:?} {:?}", x.rem_euclid(-1.0), (-x).div_euclid(2.0));
            println!("  {:?} {:?}", (3.0 as $float).hypot(4.0), x.midpoint(4.25));
            println!("  {:?} {:?} {:?}", (8.0 as $float).log2(), (100.0 as $float).log10(), (27.0 as $float).cbrt());
            println!("  {:?} {:?}", (180.0 as $float).to_radians(), (0.0 as $float).to_degrees());
            println!("  {:?} {:?}", (0.0 as $float).exp(), (1.0 as $float).ln());
        }
    )* };
}

every_float!(f32 u32 f64 u64);

// (of these the last digit is the machine's own library's: so many places,
// and no more, are the same everywhere)
fn curves() {
    let x = 0.5f64;
    println!("{:.6} {:.6} {:.6}", x.sin(), x.cos(), x.tan());
    println!("{:.6} {:.6} {:.6}", x.asin(), x.acos(), x.atan());
    println!("{:.6} {:.6} {:.6}", x.sinh(), x.cosh(), x.tanh());
    println!("{:.6} {:.6} {:.6}", x.asinh(), 1.5f64.acosh(), x.atanh());
    println!("{:.6} {:.6} {:.6}", x.exp(), x.exp2(), x.exp_m1());
    println!("{:.6} {:.6} {:.6}", x.ln(), x.ln_1p(), 9.0f64.log(3.0));
    println!("{:.6}", x.atan2(-1.0));
    let (sine, cosine) = x.sin_cos();
    println!("{:.6} {:.6}", sine, cosine);
}

fn constants() {
    use std::f32::consts as single;
    use std::f64::consts;
    println!("{} {} {}", consts::PI, consts::TAU, consts::E);
    println!("{} {} {}", consts::SQRT_2, consts::LN_2, consts::LN_10);
    println!("{} {} {}", single::PI, single::TAU, single::E);
    println!("{} {} {}", single::SQRT_2, single::LN_2, single::LN_10);
    println!("{} {}", std::f64::MAX > 1.0e308, std::f32::EPSILON);
}

fn by_their_paths_and_as_values() {
    let mut depths = vec![2.5, -1.0, f64::NAN, 0.0, -0.0, 9.75];
    depths.sort_by(f64::total_cmp);
    println!("{:?}", depths);
    let order: fn(&f64, &f64) -> Ordering = f64::total_cmp;
    println!("{:?} {:?}", order(&1.0, &2.0), f64::total_cmp(&3.0, &3.0));
    println!("{:?}", depths.iter().copied().fold(f64::NEG_INFINITY, f64::max));
    println!("{:?}", [4.0f32, 2.25].iter().copied().map(f32::sqrt).collect::<Vec<_>>());
    println!("{:?}", [1.5f64, 2.5].iter().copied().reduce(f64::min));
    println!("{} {}", f64::powi(2.0, 10), f32::hypot(3.0, 4.0));
    let furthest: f64 = depths.iter().filter(|d| d.is_finite()).fold(0.0, |far, d| far.max(d.abs()));
    println!("{}", furthest);
}

fn cut_to_a_whole_number() {
    let whole = unsafe { 7.9f64.to_int_unchecked::<i32>() };
    let byte: u8 = unsafe { 200.5f32.to_int_unchecked() };
    println!("{} {}", whole, byte);
}

fn main() {
    f32();
    f64();
    curves();
    constants();
    by_their_paths_and_as_values();
    cut_to_a_whole_number();
}
