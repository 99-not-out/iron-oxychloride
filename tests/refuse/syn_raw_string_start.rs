// Between the `r` of a raw string and its quote there are only `#`.

fn main() {
    let said = r#~"tilde"#;
    println!("{}", said);
}
