// `(a + b) as char`, in several arms of one `match`: what SBCL knows of the
// sum is less than what Rust says of it.
fn escaped(text: &str) -> Result<String, String> {
    let mut chars = text.chars();
    let mut out = String::new();
    while let Some(c) = chars.next() {
        if c != '%' {
            out.push(c);
            continue;
        }
        let kind = chars.next().ok_or("nothing after the %")?;
        let made = match kind {
            '%' => Some('%'),
            'o' => {
                let high: u8 = digit(chars.next(), 8)?.try_into().unwrap();
                let low: u8 = digit(chars.next(), 8)?.try_into().unwrap();
                Some((high * 8 + low) as char)
            }
            'c' => {
                let letter = chars.next().ok_or("nothing to control")? as u8;
                if !(64..=95).contains(&letter) {
                    return Err(format!("no control of {letter}"));
                }
                Some(if letter == b'_' {
                    '\x7f'
                } else {
                    (letter - 64) as char
                })
            }
            'r' => {
                let letter = chars.next().ok_or("nothing to turn")? as u8;
                Some((b'z' - (letter - b'a')) as char)
            }
            '-' => None,
            other => return Err(format!("what is %{other}?")),
        };
        if let Some(made) = made {
            out.push(made);
        }
    }
    Ok(out)
}

fn digit(c: Option<char>, base: u32) -> Result<u32, String> {
    let c = c.ok_or("a digit is missing")?;
    c.to_digit(base).ok_or_else(|| format!("{c} is no digit"))
}

fn main() {
    for text in [
        "ab%%c",
        "%o72%o51",
        "%cA%c_%cZ.",
        "x%-y%rb%rz",
        "%o9",
        "%c!",
        "%q",
        "tail%",
    ] {
        println!("{:?}", escaped(text));
    }
}
