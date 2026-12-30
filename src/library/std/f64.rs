// std::f64: what the type f64 has of its own is with the type. These are the
// same numbers by the module's name, as they were first written.

pub const EPSILON: f64;
pub const INFINITY: f64;
pub const MAX: f64;
pub const MIN: f64;
pub const MIN_POSITIVE: f64;
pub const NAN: f64;
pub const NEG_INFINITY: f64;

#[core]
pub mod consts {
    pub const PI: f64;
    pub const TAU: f64;
    pub const E: f64;
    pub const SQRT_2: f64;
    pub const LN_2: f64;
    pub const LN_10: f64;

    unsupported! {
        const EULER_GAMMA, FRAC_1_PI, FRAC_1_SQRT_2, FRAC_2_PI, FRAC_2_SQRT_PI, FRAC_PI_2,
              FRAC_PI_3, FRAC_PI_4, FRAC_PI_6, FRAC_PI_8, GOLDEN_RATIO, LOG10_2, LOG10_E, LOG2_10,
              LOG2_E;
    }
}

unsupported! { const DIGITS, MANTISSA_DIGITS, MAX_10_EXP, MAX_EXP, MIN_10_EXP, MIN_EXP, RADIX; }
