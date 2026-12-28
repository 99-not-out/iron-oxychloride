// `{:?}` writes a float out in full between a ten-thousandth and ten thousand
// million million, and with an exponent outside that: the two ends, and what
// lies just to each side of them. `{}` never uses an exponent.

#[derive(Debug)]
struct Trace {
    lead: f64,
    zinc: f32,
}

fn main() {
    // from a ten-thousandth down
    let around_low = [
        0.001, 0.00025, 0.0001, 0.00010000000000000002, 0.00009999999999999999, 0.00009, 0.000052,
        0.00001234, 0.00001, 0.000009, 0.0000012, 0.0000001, 4.0e-12,
    ];
    for x in around_low {
        println!("{:?} | {} | {:e}", x, x, x);
    }
    for x in around_low {
        print!("{:?} ", -x);
    }
    println!();

    // the same in an f32
    let small: [f32; 7] = [0.002, 0.0001, 0.00009, 0.000075, 0.00001, 0.0000033, 1.5e-9];
    for x in small {
        println!("{:?} | {}", x, x);
    }

    // up to ten thousand million million, and past it
    let around_high = [
        1.0e14, 123456789012345.0, 1.0e15, 9999999999999998.0, 1.0e16, 12345678901234567.0, 2.5e17,
        1.0e21,
    ];
    for x in around_high {
        println!("{:?} | {}", x, x);
    }
    let large: [f32; 4] = [1.0e15, 9.0e15, 1.0e16, 3.0e20];
    for x in large {
        println!("{:?} | {}", x, x);
    }

    // inside other things
    println!("{:?}", vec![0.5, 0.00005, 0.0005]);
    println!("{:?}", (Some(0.00002), [0.00003f32; 2], -0.00004));
    let trace = Trace { lead: 0.000011, zinc: 0.000099 };
    println!("{:?}", trace);
    println!("{:#?}", trace);
    let nothing: Option<f64> = None;
    println!("{:?} {:?}", nothing, Ok::<f64, f32>(0.00006));

    // with a width, a sign and a precision: a precision writes it out in full
    println!("[{:12?}] [{:<12?}] [{:+?}] [{:012?}]", 0.00002, 0.00003, 0.00004, 0.00005);
    println!("[{:.7?}] [{:.2?}] [{:10.6?}]", 0.00002, 0.00003, 0.00004);

    // worked out, not written
    let step = 0.1 * 0.0003;
    let tenth_of = |x: f64| x / 10.0;
    println!("{:?} {:?} {:?}", step, tenth_of(0.0007), tenth_of(tenth_of(0.01)));
    println!("{:?}", (1..=6).map(|n| 1.0 / 10f64.powi(n)).collect::<Vec<f64>>());
}
