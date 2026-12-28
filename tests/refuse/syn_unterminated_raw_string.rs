// A raw string ends with as many `#` as it began with.

fn main() {
    let said = r##"one "#" is not enough"#;
    println!("{}", said);
}
