// {:e} with a precision: that many decimals, the exact value rounded half to even.
// Without one, a float prints its shortest digits and an integer all of its own.

fn main() {
    // a float keeps the decimals it is asked for
    let reading = 1234.5;
    println!("{:e} {:.2e} {:.0e} {:.6e} {:E} {:.1E}", reading, reading, reading, reading, reading, reading);
    println!("{:.0e} {:.0e} {:.0e} {:.0e}", 2500.0, 3500.0, 2500.1, 9.5);
    println!("{:.1e} {:.1e} {:.1e} {:.2e}", 0.125, 0.375, 0.95, 9.999);
    println!("{:.3e} {:.4e} {:.10e}", 99999.0, 1e21, 2.0 / 3.0);
    println!("{:.2e} {:.2e} {:e} {:e}", 0.0, -0.0, 0.0, -0.0);
    println!("{:.3e} {:.1e} {:e}", -62.875, -0.00026, -4096.0);

    // what is not a number has no digits to round
    println!("{:.2e} {:.2e} {:.2e}", f64::INFINITY, f64::NEG_INFINITY, f64::NAN);

    // the far ends
    println!("{:.3e} {:.5e} {:.3e} {:e}", f64::MAX, f64::MIN_POSITIVE, 5e-324, 5e-324);

    // an f32 is rounded from what it holds, not from what was written
    let single = 1.1f32;
    println!("{:.3e} {:e} {:.9e} {:.8e}", single, single, single, 16777217.0f32);

    // an integer: all its digits, less the zeros at the end
    println!("{:e} {:e} {:e} {:e} {:E}", 1500, 120300, 7, 0, 90u8);
    println!("{:e} {:e} {:e}", u64::MAX, i64::MIN, u128::MAX);
    println!("{:.0e} {:.0e} {:.0e} {:.0e} {:.0e}", 2500, 3500, 2501, 25, 5);
    println!("{:.1e} {:.1e} {:.1e} {:.1e}", 1250, 1350, 1251, 12);
    println!("{:.3e} {:.2e} {:.2e} {:.5e} {:.2e}", 99999, 9995, 9985, 42, 0);
    println!("{:.1e} {:.0e} {:.3e} {:.2e}", -1250, -95, u64::MAX, u128::MAX);

    // digits enough to tell a number from the power of ten beside it
    let nines = 99_999_999_999_999_999u64;
    println!("{:.16e} {:.2e} {:.16e} {:.3e}", nines, nines, 1000.0000000000001, 1000.0000000000001);

    // with a sign, a width, and zeros
    println!("[{:+e}] [{:+.1e}] [{:010.2e}] [{:>12e}]", 1500.0, -0.00026, reading, 1500.0);
    println!("[{:<12.1e}] [{:^12e}] [{:*>10.0e}] [{:+08e}]", 1500.0, 2.5, 7e7, 12);
    println!("[{:8e}] [{:<8.1e}] [{:08.1e}] [{:+e}]", 1500, 1549, -1551, 0);

    // and a precision that an argument gives
    let places = 3;
    println!("{:.*e} {:.places$e} {:>12.0$e}|", places, reading, 0.5, 31415.0);
}
