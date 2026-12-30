// std::f32: what the type f32 has of its own is with the type. These are the
// same numbers by the module's name, as they were first written.

pub const EPSILON: f32;
pub const INFINITY: f32;
pub const MAX: f32;
pub const MIN: f32;
pub const MIN_POSITIVE: f32;
pub const NAN: f32;
pub const NEG_INFINITY: f32;

#[core]
pub mod consts {
    pub const PI: f32;
    pub const TAU: f32;
    pub const E: f32;
    pub const SQRT_2: f32;
    pub const LN_2: f32;
    pub const LN_10: f32;

    unsupported! {
        const EULER_GAMMA, FRAC_1_PI, FRAC_1_SQRT_2, FRAC_2_PI, FRAC_2_SQRT_PI, FRAC_PI_2,
              FRAC_PI_3, FRAC_PI_4, FRAC_PI_6, FRAC_PI_8, GOLDEN_RATIO, LOG10_2, LOG10_E, LOG2_10,
              LOG2_E;
    }
}

unsupported! { const DIGITS, MANTISSA_DIGITS, MAX_10_EXP, MAX_EXP, MIN_10_EXP, MIN_EXP, RADIX; }
