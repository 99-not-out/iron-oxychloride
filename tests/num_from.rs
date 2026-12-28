// A number made `from` another, where nothing can be lost on the way: every such
// conversion that Rust has between its numbers, with bool and char, at the ends
// of the type that is converted. (Those that it has not are in
// refuse/num_from_lossy.)

// Each of the types named, made from each end of the one type.
macro_rules! widened {
    ($from:ident: $($to:ident),+) => {
        $(
            println!(
                "{} to {}: {:?} {:?}",
                stringify!($from),
                stringify!($to),
                $to::from($from::MIN),
                $to::from($from::MAX)
            );
        )+
    };
}

// The same by way of `into`, which is told what to make by where it is put.
macro_rules! turned {
    ($from:ident: $($to:ident),+) => {
        $(
            let least: $to = $from::MIN.into();
            let most: $to = $from::MAX.into();
            println!("{} into {}: {:?} {:?}", stringify!($from), stringify!($to), least, most);
        )+
    };
}

macro_rules! from_others {
    ($($to:ident),+) => {
        $(
            println!("{}: {:?} {:?}", stringify!($to), $to::from(true), $to::from(false));
        )+
    };
}

fn main() {
    widened!(u8: u8, u16, u32, u64, u128, usize, i16, i32, i64, i128, isize, f32, f64);
    widened!(u16: u16, u32, u64, u128, usize, i32, i64, i128, f32, f64);
    widened!(u32: u32, u64, u128, i64, i128, f64);
    widened!(u64: u64, u128, i128);
    widened!(u128: u128);
    widened!(usize: usize);
    widened!(i8: i8, i16, i32, i64, i128, isize, f32, f64);
    widened!(i16: i16, i32, i64, i128, isize, f32, f64);
    widened!(i32: i32, i64, i128, f64);
    widened!(i64: i64, i128);
    widened!(i128: i128);
    widened!(isize: isize);
    widened!(f32: f32, f64);
    widened!(f64: f64);

    turned!(u8: u16, usize, i16, isize, f32);
    turned!(u32: u64, i64, f64);
    turned!(i16: i32, isize, f32);
    turned!(i64: i128);
    turned!(f32: f64);

    // a bool is nought or one, of any number
    from_others!(u8, u16, u32, u64, u128, usize, i8, i16, i32, i64, i128, isize, f32, f64);
    let lit: f64 = true.into();
    let dark: u8 = false.into();
    println!("{} {}", lit, dark);

    // a char is where it stands among the chars, which a u32 always holds
    println!("{} {} {}", u32::from('a'), u64::from('\u{10FFFF}'), u128::from('\0'));
    let stands: u32 = 'é'.into();
    println!("{} {:?}", stands, char::from(233u8));

    // a number that nothing gives a type to is of the one type that will do, if
    // there is one, and is otherwise what it would have been: an i32, an f64
    println!("{} {} {}", u8::from(255), i8::from(-128), f32::from(0.1));
    println!("{} {} {}", i64::from(-5), f64::from(7), f64::from(0.1));
    let lamps = 5;
    let lit_ones = u16::from(lamps);
    let as_it_is: u8 = lamps;
    println!("{} {} {}", lit_ones, as_it_is, lamps.leading_zeros());

    // the conversion as a function that is handed on
    let wide: Vec<u64> = vec![1u8, 2, 255].into_iter().map(u64::from).collect();
    let exact: Vec<f64> = vec![1.5f32, -2.25].into_iter().map(f64::from).collect();
    let places: Vec<u32> = "héllo".chars().map(u32::from).collect();
    let marks: Vec<i32> = vec![true, false].into_iter().map(i32::from).collect();
    let small: Vec<u8> = vec![1, 2, 3].into_iter().map(u8::from).collect();
    println!("{:?} {:?} {:?} {:?} {:?}", wide, exact, places, marks, small);
    let total: u64 = [200u8, 100, 50].iter().copied().map(u64::from).sum();
    println!("{}", total);
}
