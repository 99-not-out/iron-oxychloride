// `sum` and `product` add and multiply one number at a time, and each time may be
// the one that overflows: then they panic there and then, whatever the numbers
// that come after would have brought the total back to. Of no numbers the sum is
// nought and the product is one; of no floats the sum is the nought below nought.

use std::fmt::Debug;
use std::panic::{catch_unwind, UnwindSafe};

fn tried<T: Debug>(what: &str, work: impl FnOnce() -> T + UnwindSafe) {
    match catch_unwind(work) {
        Ok(answer) => println!("{}: {:?}", what, answer),
        Err(_) => println!("{}: a panic", what),
    }
}

fn main() {
    // a total that comes back within the type has still been out of it
    let out_and_back = vec![i32::MAX, 1, -1];
    tried("most + 1 - 1", move || out_and_back.iter().sum::<i32>());
    let never_out = vec![-1, i32::MAX, 1];
    tried("-1 + most + 1", move || never_out.iter().sum::<i32>());
    let doubled = vec![i32::MAX, 2, 0];
    tried("most * 2 * 0", move || doubled.iter().product::<i32>());
    let nought_first = vec![0, i32::MAX, 2];
    tried("0 * most * 2", move || nought_first.iter().product::<i32>());
    let below = vec![i32::MIN, -1, 1];
    tried("least - 1 + 1", move || below.into_iter().sum::<i32>());

    // the narrowest
    tried("200 + 55 in a u8", || vec![200u8, 55].into_iter().sum::<u8>());
    tried("200 + 56 in a u8", || vec![200u8, 56].into_iter().sum::<u8>());
    tried("15 * 17 in a u8", || vec![15u8, 17].into_iter().product::<u8>());
    tried("16 * 16 in a u8", || vec![16u8, 16].into_iter().product::<u8>());
    tried("-100 - 28 in an i8", || vec![-100i8, -28].iter().sum::<i8>());
    tried("-100 - 29 in an i8", || vec![-100i8, -29].iter().sum::<i8>());
    tried("-64 * 2 in an i8", || vec![-64i8, 2].iter().product::<i8>());
    tried("64 * 2 in an i8", || vec![64i8, 2].iter().product::<i8>());

    // the one that fills a machine word
    tried("up to the most i64", || vec![i64::MAX - 5, 2, 3].into_iter().sum::<i64>());
    tried("past the most i64", || vec![i64::MAX - 5, 2, 3, 1, -1].into_iter().sum::<i64>());
    tried("down to the least i64", || vec![i64::MIN + 1, -1].into_iter().sum::<i64>());
    tried("past the least i64", || vec![-1, i64::MIN, 1].into_iter().sum::<i64>());
    tried("up to the most u64", || vec![u64::MAX - 5, 5].iter().sum::<u64>());
    tried("two halves of a u64", || vec![1u64 << 63, 1 << 63].iter().sum::<u64>());
    tried("20 factorial", || (1..=20u64).product::<u64>());
    tried("21 factorial", || (1..=21u64).product::<u64>());
    tried("21 factorial in an i64", || (1..=21i64).product::<i64>());
    tried("a billion cubed", || vec![1_000_000_000i64; 3].iter().product::<i64>());

    // the widest
    tried("33 factorial in an i128", || (1..=33i128).product::<i128>());
    tried("34 factorial in an i128", || (1..=34i128).product::<i128>());
    tried("34 factorial in a u128", || (1..=34u128).product::<u128>());
    tried("35 factorial in a u128", || (1..=35u128).product::<u128>());
    tried("two halves of a u128", || vec![1u128 << 127, 1 << 127].into_iter().sum::<u128>());

    // of what a chain hands on
    tried("1 to 100", || (1..=100).sum::<i32>());
    tried("1 to 92681", || (1..=92681u32).sum::<u32>());
    tried("1 to 92682", || (1..=92682u32).sum::<u32>());
    tried("the squares to 1000", || (1..=1000u32).map(|n| n * n).sum::<u32>());
    tried("the lengths", || ["ash", "birch", "cedar"].iter().map(|tree| tree.len()).sum::<usize>());
    tried("the odd ones under 8", || (1..8u8).filter(|n| n % 2 == 1).product::<u8>());
    tried("the odd ones under 10", || (1..10u8).filter(|n| n % 2 == 1).product::<u8>());

    // of none
    let none: Vec<i32> = Vec::new();
    let total: i32 = none.iter().sum();
    let all: i32 = none.iter().product();
    println!("of none: {} {}", total, all);
    let no_floats: Vec<f64> = Vec::new();
    let nothing: f64 = no_floats.iter().sum();
    let unit: f64 = no_floats.iter().product();
    println!("of no floats: {:?} {:?}", nothing, unit);
    let no_singles: Vec<f32> = Vec::new();
    println!("of no f32s: {:?} {:?}", no_singles.iter().sum::<f32>(), no_singles.iter().product::<f32>());

    // floats do not overflow: they go to infinity, and to what is not a number
    println!("{:?}", vec![0.0].into_iter().sum::<f64>());
    println!("{:?}", vec![-0.0].into_iter().sum::<f64>());
    println!("{:?}", vec![-0.0, -0.0].iter().sum::<f64>());
    println!("{:?}", vec![-0.0, 0.0].iter().sum::<f64>());
    println!("{:?}", vec![-0.0f32].iter().sum::<f32>());
    println!("{:?}", vec![-0.0, 1.0].iter().product::<f64>());
    println!("{:?}", vec![1e308, 1e308].iter().sum::<f64>());
    println!("{:?}", vec![1e308, 1e308, f64::NEG_INFINITY].iter().sum::<f64>());
    println!("{:?}", vec![1e200, 1e200].iter().product::<f64>());
    println!("{:?}", vec![0.1; 10].iter().sum::<f64>());
    println!("{:?}", vec![0.1f32; 10].iter().sum::<f32>());
    println!("{:?}", vec![1.1f32; 10].iter().product::<f32>());
}
