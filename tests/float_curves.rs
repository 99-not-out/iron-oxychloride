// Fractions: the middle of two, the curve of a hanging chain, what a float is made of,
// and the constants of a type that is written in angle brackets.

use std::hint::black_box;

macro_rules! farthest {
    ($kind:ty) => {
        (<$kind>::INFINITY, <$kind>::NEG_INFINITY, <$kind>::MAX, <$kind>::EPSILON)
    };
}

fn middles() {
    println!("{} {}", 1.5f64.midpoint(4.0), f64::midpoint(-3.0, 10.0));
    println!("{} {}", f64::MAX.midpoint(f64::MAX), f64::MAX.midpoint(-f64::MAX));
    println!("{}", f64::MIN_POSITIVE.midpoint(f64::MIN_POSITIVE));
    println!("{} {}", f64::INFINITY.midpoint(1.0), f64::INFINITY.midpoint(f64::NEG_INFINITY));
    println!("{} {}", f64::NAN.midpoint(2.0), 5e-324f64.midpoint(5e-324));
    println!("{} {}", f64::MAX.midpoint(5e-324), (-f64::MAX).midpoint(-1e308));
    println!("{} {}", 0.25f32.midpoint(0.75), f32::MAX.midpoint(f32::MAX / 2.0));
    println!("{} {}", f32::MAX.midpoint(f32::MAX), 1e-45f32.midpoint(3e-45));
    let spans = [2.5f64, 7.0, 11.25];
    let mut gaps = Vec::new();
    for pair in spans.windows(2) {
        gaps.push(f64::midpoint(pair[0], pair[1]));
    }
    println!("{:?}", gaps);
}

fn curves() {
    let sag: f64 = black_box(0.75);
    println!("{} {} {}", sag.sinh(), sag.cosh(), sag.tanh());
    println!("{} {} {}", sag.asinh(), 1.75f64.acosh(), sag.atanh());
    println!("{} {} {}", (-sag).asinh(), 0.5f64.acosh(), 1.5f64.atanh());
    println!("{} {}", 1.0f64.atanh(), (-1.0f64).atanh());
    println!("{} {} {}", 27.0f64.cbrt(), (-8.0f64).cbrt(), 2.0f64.cbrt());
    println!("{} {} {}", 10.0f64.exp2(), 0.5f64.exp2(), (-1074.0f64).exp2());
    println!("{} {}", 1e-10f64.exp_m1(), 1e-10f64.ln_1p());
    println!("{} {} {}", 81.0f64.log(3.0), 2.0f64.log(10.0), (-2.0f64).log(10.0));
    println!("{} {}", 3.0f64.copysign(-0.0), (-3.0f64).copysign(2.0));
    println!("{} {}", 7.5f64.rem_euclid(2.0), (-7.5f64).rem_euclid(2.0));
    println!("{} {}", 7.5f64.rem_euclid(-2.0), (-7.5f64).rem_euclid(-2.0));
    println!("{} {}", 7.5f64.div_euclid(2.0), (-7.5f64).div_euclid(2.0));
    println!("{} {}", 7.5f64.div_euclid(-2.0), (-7.5f64).div_euclid(-2.0));
    let (rise, run) = 0.5f64.sin_cos();
    println!("{} {}", rise, run);
    let slack: f32 = black_box(0.75);
    println!("{} {} {}", slack.sinh(), slack.cosh(), slack.tanh());
    println!("{} {} {}", slack.asinh(), 1.75f32.acosh(), slack.atanh());
    println!("{} {} {}", 27.0f32.cbrt(), 0.5f32.exp2(), 81.0f32.log(3.0));
    println!("{} {}", 3.0f32.copysign(-1.0), (-7.5f32).rem_euclid(2.0));
}

fn made_of() {
    println!("{:#x} {:#x}", 1.0f64.to_bits(), (-2.5f32).to_bits());
    println!("{:#x} {:#x}", (-0.0f64).to_bits(), f32::INFINITY.to_bits());
    println!("{:#x} {:#x}", f64::NEG_INFINITY.to_bits(), f64::MAX.to_bits());
    println!("{} {}", f64::from_bits(0x4009_21FB_5444_2D18), f32::from_bits(0x3F00_0000));
    println!("{} {}", f64::from_bits(f64::MIN_POSITIVE.to_bits() - 1), f32::from_bits(0xC2F6_0000));
    println!("{} {}", f64::from_bits(0x8000_0000_0000_0000), f64::from_bits(1));
    let next_up = f64::from_bits(1.0f64.to_bits() + 1);
    println!("{} {}", next_up > 1.0, next_up - 1.0 == f64::EPSILON);
    let ulps: Vec<u32> = [1.0f32, 1.5, 2.0].iter().map(|x| x.to_bits() >> 23).collect();
    println!("{:?}", ulps);
    println!("{}", f64::from_bits(u64::MAX).is_nan());
}

fn not_numbers() {
    println!("{} {}", f64::NAN.is_sign_negative(), f32::NAN.is_sign_negative());
    println!("{:#x} {:#x}", f64::NAN.to_bits(), f32::NAN.to_bits());
    println!("{} {}", (-f64::NAN).is_sign_negative(), f64::NAN.copysign(-1.0).is_sign_negative());
    println!("{}", (-f64::NAN).copysign(1.0).is_sign_positive());
    // a number that an instruction could not give has the same sign whichever it was
    let nought = black_box(0.0f64);
    let below = black_box(-4.0f64);
    let from_division = (nought / nought).is_sign_negative();
    println!("{} {}", below.sqrt().is_nan(), below.sqrt().is_sign_negative() == from_division);
    let endless = black_box(f64::INFINITY);
    println!("{}", (endless - endless).is_sign_negative() == from_division);
}

fn by_their_types() {
    println!("{:?}", farthest!(f64));
    println!("{:?}", farthest!(f32));
    println!("{} {} {}", <f64>::MIN_POSITIVE, <u8>::MAX, <i16>::MIN);
    println!("{} {}", <u32>::BITS, <f64>::NAN.is_nan());
    println!("{} {}", <f64>::max(2.5, 1.5), <u16>::from(200u8));
    println!("{:?} {}", <i32>::from_str_radix("-7f", 16), <char>::from(66u8));
    println!("{}", <f32>::sqrt(2.25));
}

fn main() {
    middles();
    curves();
    made_of();
    not_numbers();
    by_their_types();
}
