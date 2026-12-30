// A String is something to write text to, and has the functions of
// `fmt::Write` for that once the trait is in scope.

use std::fmt::Write;

fn entered(log: &mut String, watch: u32) -> std::fmt::Result {
    log.write_str("watch ")?;
    log.write_char('#')?;
    write!(log, "{watch}")
}

fn main() {
    let mut log = String::new();
    log.write_str("bosun").unwrap();
    log.write_char(':').unwrap();
    println!("{log} {:?}", log.write_str(" ready"));
    entered(&mut log, 3).unwrap();
    println!("{log}");
    let behind = &mut log;
    behind.write_char('é').unwrap();
    println!("{}", behind.len());
}
