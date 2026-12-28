// A number that nothing gives a type to is an i32, and a number with a point an
// f64. Where what is asked for is made From one type only of that kind, the
// number is of that type, as in `u8::from(7)`. Where it is made From several,
// the number stays what it would have been, and that has to be one of them:
// an i64 is made From an i32, and a u64 is not.

fn settled_by_what_is_asked() -> u64 {
    let one_kind = u8::from(200) - u8::from(i8::from(-3).unsigned_abs());
    let floats = f32::from(0.5) + f32::from(1.5);
    u64::from(one_kind) + floats as u64
}

fn left_as_they_were() -> i64 {
    let whole = i64::from(5) + i128::from(6) as i64;
    let exact = f64::from(7) + f64::from(2.5);
    whole + exact as i64
}

fn settled_afterwards() -> u16 {
    let lamps = 5;
    let lit = u16::from(lamps);
    let as_it_is: u8 = lamps;
    let each: Vec<u8> = vec![1, 2, 3].into_iter().map(u8::from).collect();
    lit + u16::from(as_it_is) + u16::from(each[0])
}

fn never_settled() -> u64 {
    let wide = u64::from(5);
    let single = f32::from(7);
    let short = i16::from(-5);
    let place = usize::from(5);
    let fathoms = 300;
    let deep = u64::from(fathoms);
    wide + single as u64 + short as u64 + place as u64 + deep
}

fn main() {
    println!("{} {}", settled_by_what_is_asked(), left_as_they_were());
    println!("{} {}", settled_afterwards(), never_settled());
}
