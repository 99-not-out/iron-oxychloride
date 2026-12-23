// std::mem's functions, and a float turned into an integer without the checks `as` makes.
use std::mem;

#[derive(Debug)]
struct Cargo {
    label: String,
}

fn main() {
    // mem::drop is the prelude's drop by its full name: the value is gone afterwards
    let spare = Cargo { label: String::from("ballast") };
    let boxed = Box::new(7);
    let unload = move || {
        println!("unloading {:?} and {}", spare, boxed);
        mem::drop(spare);
        std::mem::drop(boxed);
    };
    unload();
    drop(Cargo { label: String::from("empty") });

    let mut port = String::from("left");
    let mut starboard = String::from("right");
    mem::swap(&mut port, &mut starboard);
    println!("{} {}", port, starboard);
    let was = mem::replace(&mut port, String::from("centre"));
    println!("{} {}", was, port);
    let mut log = vec![3, 1];
    let taken = mem::take(&mut log);
    println!("{:?} {:?}", taken, log);
    let mut n = 4u8;
    let before = mem::replace(&mut n, 9);
    println!("{} {}", before, n);

    // to_int_unchecked gives the whole part of a float that the integer type can hold;
    // for one it cannot hold, Rust promises nothing at all
    let whole: u8 = unsafe { 7.9_f32.to_int_unchecked() };
    let below = unsafe { (-3.99_f64).to_int_unchecked::<i16>() };
    let big = unsafe { 4_000_000_000.5_f64.to_int_unchecked::<u32>() };
    let wide = unsafe { (-1.0e15_f64).to_int_unchecked::<i64>() };
    println!("{} {} {} {}", whole, below, big, wide);
}
