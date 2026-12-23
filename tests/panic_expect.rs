fn parse(s: &str) -> Result<i32, String> {
    s.parse::<i32>().map_err(|_| format!("`{}` is not a number", s))
}

fn main() {
    println!("{}", parse("12").expect("first"));
    let r: Result<i32, String> = parse("twelve");
    println!("{}", r.expect("second parse failed"));
}
