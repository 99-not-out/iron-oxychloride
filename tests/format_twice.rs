// A name inside the braces of a format string, more than once: a constant, a static, a
// variable. Each is read, and nothing is worked out twice.

const LIMIT: i32 = 36;
const RATIO: f64 = 2.5;
const WIDE: u64 = 18_000_000_000_000_000_000;
static NAME: &str = "gauge";
static FLOOR: i8 = -4;

struct Reading {
    of: &'static str,
}

impl Reading {
    const MOST: u16 = 900;

    fn say(&self, got: u16) -> String {
        let most = Self::MOST;
        format!("{} at {got} of {most}, {most} being the most", self.of)
    }
}

fn bump(count: &mut u32) -> u32 {
    *count += 1;
    println!("(bumped to {count})");
    *count
}

fn main() {
    let got = 7;
    println!("{LIMIT} then {got} then {LIMIT}");
    println!("{got} {got} {NAME} {NAME}");
    let said = format!("over {LIMIT}: {got}, under {LIMIT}");
    println!("{said}");
    println!("{LIMIT:>4}|{LIMIT:<4}|{got:03}|{RATIO:6.2}|{RATIO}");
    println!("{WIDE} {WIDE:e} {FLOOR} {FLOOR:+}");
    let mut count = 0;
    println!("{LIMIT} {} {LIMIT} {}", bump(&mut count), bump(&mut count));
    let width = 6;
    println!("[{LIMIT:width$}] [{LIMIT:<width$}] [{RATIO:width$.1}]");
    assert!(got < LIMIT, "{got} is not under {LIMIT}, and {LIMIT} is the limit");
    let text = String::from("twill");
    println!("{text} {text:?} {text}");
    eprintln!("{LIMIT} and {LIMIT} to the other stream");
    let mut line = String::new();
    use std::fmt::Write;
    write!(line, "{RATIO}/{RATIO}/{LIMIT}").unwrap();
    writeln!(line, " {NAME}{NAME}").unwrap();
    print!("{line}");
    println!("{}", Reading { of: "steam" }.say(650));
    let mixed = format!("{0} {LIMIT} {0} {LIMIT} {1}", got + 1, RATIO * 2.0);
    println!("{mixed}");
}
