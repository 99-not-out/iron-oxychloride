// `%` on floats is exact: what is left of the dividend once the divisor has been
// taken from it a whole number of times, with nothing rounded on the way. It has
// the dividend's sign, a nought that comes out keeps that sign, and where there is
// no answer it is NaN.

use std::f64::consts::PI;

const QUARTER_TURN: f64 = 450.0 % 360.0;

// A number as short as it can be written and still be told from its neighbours:
// the very large and the very small ones with an exponent.
fn shown(x: f64) -> String {
    let size = x.abs();
    if x.is_finite() && x != 0.0 && (size < 1e-4 || size >= 1e16) {
        format!("{:e}", x)
    } else {
        format!("{}", x)
    }
}

fn shown_single(x: f32) -> String {
    let size = x.abs();
    if x.is_finite() && x != 0.0 && (size < 1e-4 || size >= 1e16) {
        format!("{:e}", x)
    } else {
        format!("{}", x)
    }
}

fn wrapped(angle: f64) -> f64 {
    let turn = 2.0 * PI;
    let mut left = angle % turn;
    if left < 0.0 {
        left += turn;
    }
    left
}

// how many whole steps of `step` there are in `span`, and what is over
fn stepped(span: f64, step: f64) -> (f64, f64) {
    let over = span % step;
    ((span - over) / step, over)
}

fn main() {
    // written out, where the compiler may work them out itself
    println!("{} {} {}", 1.0 % 0.1, 1e18 % 3.0, 1000.0 % (2.0 * PI));
    println!("{} {} {}", 7.5 % 2.0, -7.5 % 2.0, 7.5 % -2.0);
    println!("{} {} {}", 0.3 % 0.1, 5.5f32 % 0.1, 1.0f32 % 0.3);
    println!("{} {}", QUARTER_TURN, shown(1e300 % 1e-300));

    // and of numbers that are only known when the program runs
    let tenth = "0.1".parse::<f64>().unwrap();
    let one = tenth * 10.0;
    println!("{} {}", one % tenth, (one * 3.0) % tenth);
    println!("{} {}", wrapped(1000.0), wrapped(-1000.0));
    println!("{} {}", wrapped(1e22), wrapped(-0.0));
    println!("{:?} {:?}", stepped(1.0, 0.1), stepped(2.0, 0.25));
    println!("{:?} {:?}", stepped(1e18, 3.0), stepped(-9.0, 0.7));

    let mut swing = 123456.789;
    swing %= 0.001;
    println!("{}", shown(swing));
    let mut beat = 16777216.0f32;
    beat %= 3.0;
    println!("{}", beat);

    // every pair of these, the first by the second
    let ends = [
        0.0,
        -0.0,
        1.0,
        -1.0,
        0.1,
        0.3,
        -2.5,
        7.0,
        1e18,
        -1e-7,
        6.283185307179586,
        f64::MAX,
        f64::MIN_POSITIVE,
        5e-324,
        f64::INFINITY,
        f64::NEG_INFINITY,
        f64::NAN,
    ];
    for a in ends {
        let row: Vec<String> = ends.iter().map(|b| shown(a % *b)).collect();
        println!("{} % each: {}", shown(a), row.join(" "));
    }

    let single_ends = [
        0.0f32,
        -0.0,
        1.0,
        -1.0,
        0.1,
        0.3,
        -2.5,
        7.0,
        1e18,
        -1e-7,
        6.2831855,
        f32::MAX,
        f32::MIN_POSITIVE,
        1e-45,
        f32::INFINITY,
        f32::NEG_INFINITY,
        f32::NAN,
    ];
    for a in single_ends {
        let row: Vec<String> = single_ends.iter().map(|b| shown_single(a % *b)).collect();
        println!("{} % each: {}", shown_single(a), row.join(" "));
    }
}
