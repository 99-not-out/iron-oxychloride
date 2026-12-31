// The numbers that std::f64::consts and std::f32::consts have names for.
macro_rules! show {
    ($kind:ident: $($name:ident)+) => {
        $(println!("{} {:?} {:x}", stringify!($name), std::$kind::consts::$name, std::$kind::consts::$name.to_bits());)+
    };
}

fn main() {
    show!(f64: PI TAU E SQRT_2 LN_2 LN_10 FRAC_PI_2 FRAC_PI_3 FRAC_PI_4 FRAC_PI_6 FRAC_PI_8
        FRAC_1_PI FRAC_2_PI FRAC_2_SQRT_PI FRAC_1_SQRT_2 LOG2_E LOG10_E LOG2_10 LOG10_2);
    show!(f32: PI TAU E SQRT_2 LN_2 LN_10 FRAC_PI_2 FRAC_PI_3 FRAC_PI_4 FRAC_PI_6 FRAC_PI_8
        FRAC_1_PI FRAC_2_PI FRAC_2_SQRT_PI FRAC_1_SQRT_2 LOG2_E LOG10_E LOG2_10 LOG10_2);
    println!("{:.3}", (90.0_f64).to_radians() / std::f64::consts::FRAC_PI_2);
}
