// TryFrom and TryInto between the integer types: a conversion that says when the number
// does not fit, where `as` would quietly keep the low bits.
use std::convert::TryFrom;
use std::num::TryFromIntError;

fn level(reading: i64) -> Result<u8, TryFromIntError> {
    u8::try_from(reading)
}

fn index(offset: i32) -> Option<usize> {
    usize::try_from(offset).ok()
}

fn pack(values: &[i64]) -> Result<Vec<i16>, TryFromIntError> {
    values.iter().map(|&v| i16::try_from(v)).collect()
}

fn checksum(parts: &[u64]) -> Result<u32, Box<dyn std::error::Error>> {
    let mut sum = 0u32;
    for &part in parts {
        let small: u32 = part.try_into()?;
        sum = sum.wrapping_add(small);
    }
    Ok(sum)
}

fn main() {
    // T::try_from(n)
    println!("{:?} {:?} {:?}", level(200), level(256), level(-1));
    println!("{:?} {:?}", u8::try_from(255u32), i8::try_from(128u8));
    println!("{:?} {:?}", i8::try_from(-128i64), i8::try_from(-129i64));
    println!("{:?} {:?}", u16::try_from(-1i8), u64::try_from(i64::MIN));
    println!("{:?} {:?}", i64::try_from(u64::MAX), i64::try_from(u64::MAX / 2));
    println!("{:?} {:?}", u32::try_from(4_294_967_295u64), u32::try_from(4_294_967_296u64));
    println!("{:?} {:?}", i32::try_from(1u128 << 100), u128::try_from(-5i128));
    println!("{:?} {:?} {:?}", index(3), index(-3), usize::try_from(u64::MAX));
    println!("{:?} {:?}", isize::try_from(usize::MAX), i128::try_from(u64::MAX));

    // n.try_into(), where what is wanted says which type to convert to
    let wide: i64 = 70_000;
    let narrow: Result<u16, _> = wide.try_into();
    let fits: Result<u32, _> = wide.try_into();
    println!("{:?} {:?}", narrow, fits);
    let small: u8 = 200i32.try_into().unwrap();
    let signed: i8 = small.try_into().unwrap_or(i8::MAX);
    println!("{} {}", small, signed);
    let count: usize = (-1i32).try_into().unwrap_or_default();
    println!("{}", count);

    // the error: what it prints, and that it is an Error like any other
    let failed = u8::try_from(1000).unwrap_err();
    println!("{} / {:?}", failed, failed);
    match i16::try_from(40_000u32) {
        Ok(n) => println!("fits: {}", n),
        Err(e) => println!("does not fit: {}", e),
    }
    println!("{:?}", pack(&[1, -2, 30_000]));
    println!("{:?}", pack(&[1, 40_000]));
    println!("{:?}", checksum(&[1, 2, 3]).ok());
    match checksum(&[1, u64::MAX]) {
        Ok(sum) => println!("{}", sum),
        Err(e) => println!("checksum failed: {}", e),
    }
    println!("{}", u8::try_from(256).is_err());

    // `as` keeps the low bits where try_from refuses
    println!("{} {:?}", 300i32 as u8, u8::try_from(300i32));
}
