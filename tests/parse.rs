// str::parse and its errors, which have to print the way Rust prints them.

fn show_int(text: &str) {
    match text.parse::<i32>() {
        Ok(n) => println!("{:?} -> Ok({})", text, n),
        Err(e) => println!("{:?} -> Err({:?}) \"{}\"", text, e, e),
    }
}

fn show_u8(text: &str) {
    match text.parse::<u8>() {
        Ok(n) => println!("{:?} -> Ok({})", text, n),
        Err(e) => println!("{:?} -> Err({:?}) \"{}\"", text, e, e),
    }
}

fn show_float(text: &str) {
    match text.parse::<f64>() {
        Ok(x) => println!("{:?} -> Ok({:?})", text, x),
        Err(e) => println!("{:?} -> Err({:?}) \"{}\"", text, e, e),
    }
}

fn port(text: &str) -> Result<u16, String> {
    let n: u16 = text.trim().parse().map_err(|e: std::num::ParseIntError| e.to_string())?;
    Ok(n)
}

fn double(text: &str) -> Result<i64, std::num::ParseIntError> {
    let n = text.parse::<i64>()?;
    Ok(n * 2)
}

fn main() {
    for text in ["42", "-42", "+42", " 42", "42 ", "", "-", "+", "4_2", "12a", "2147483647",
                 "2147483648", "-2147483648", "-2147483649", "0x10", "007", "٣"] {
        show_int(text);
    }
    for text in ["255", "256", "-1", "-0", "+0", "0"] {
        show_u8(text);
    }
    for text in ["1.5", "-0.0", ".5", "5.", "1e3", "1E-2", "1.e2", "+7", "inf", "-Infinity", "NaN",
                 "", ".", "e5", "1e", "1.5.2", " 1.5", "1e400", "1e-400", "0.1", "123456789012345678901234567890",
                 "4.9e-324", "1.7976931348623157e308", "1.8e308", "0x1p3", "1_000.0", "--1"] {
        show_float(text);
    }
    println!("{:?} {:?} {:?}", port(" 8080 "), port("http"), port("70000"));
    println!("{:?} {:?}", double("21"), double("x"));
    let e = "nope".parse::<i32>().unwrap_err();
    println!("{:#?}", e);
    let f: f32 = "0.1".parse().unwrap();
    println!("{} {}", f, "16777217".parse::<f32>().unwrap());
    let parsed: Vec<Result<u8, std::num::ParseIntError>> = "1 2 x 300".split(' ').map(|w| w.parse::<u8>()).collect();
    println!("{:?}", parsed);
    let sum: i32 = "1,2,3".split(',').map(|w| w.parse::<i32>().unwrap()).sum();
    println!("{}", sum);
}
