// fmt::Write: a writer of the program's own, in a bound, and behind `dyn`;
// a `fmt` that fails, and who hears of it; `format_args!`, and what else a
// Formatter can be asked.

use std::fmt::{self, Alignment, Debug, Display, Formatter, Write};
use std::panic;

/// Keeps what fits, and says when no more does.
struct Slate {
    room: usize,
    text: String,
}
impl Write for Slate {
    fn write_str(&mut self, more: &str) -> fmt::Result {
        if more.len() > self.room {
            return Err(fmt::Error);
        }
        self.room -= more.len();
        self.text.push_str(more);
        Ok(())
    }
}

/// Sets what is written to it in by four.
struct Inset<'a, W: Write> {
    to: &'a mut W,
    fresh: bool,
}
impl<W: Write> Write for Inset<'_, W> {
    fn write_str(&mut self, text: &str) -> fmt::Result {
        for c in text.chars() {
            self.write_char(c)?;
        }
        Ok(())
    }
    fn write_char(&mut self, c: char) -> fmt::Result {
        if self.fresh && c != '\n' {
            self.to.write_str("    ")?;
        }
        self.fresh = c == '\n';
        self.to.write_char(c)
    }
}

fn greet<W: Write>(out: &mut W, name: &str) -> fmt::Result {
    write!(out, "hello, {name}")?;
    out.write_char('!')?;
    writeln!(out)
}

fn greet_all(out: &mut dyn Write, names: &[&str]) -> fmt::Result {
    for name in names {
        greet_one(out, name)?;
    }
    out.write_str("--\n")
}
fn greet_one(out: &mut (impl Write + ?Sized), name: &str) -> fmt::Result {
    write!(out, "{:>6}|", name)
}

struct Grid(Vec<Vec<i32>>);
impl Display for Grid {
    fn fmt(&self, f: &mut Formatter<'_>) -> fmt::Result {
        for row in &self.0 {
            greet_one(f, "row")?;
            for cell in row {
                write!(f, " {cell}")?;
            }
            f.write_char('\n')?;
        }
        f.write_fmt(format_args!("{} rows", self.0.len()))
    }
}

struct Picky(i32);
impl Display for Picky {
    fn fmt(&self, f: &mut Formatter<'_>) -> fmt::Result {
        if self.0 < 0 {
            Err(fmt::Error)
        } else {
            write!(f, "{}", self.0)
        }
    }
}
impl Debug for Picky {
    fn fmt(&self, f: &mut Formatter<'_>) -> fmt::Result {
        f.debug_tuple("Picky")
            .field(&format_args!("{self}"))
            .finish()
    }
}

struct Asked;
impl Display for Asked {
    fn fmt(&self, f: &mut Formatter<'_>) -> fmt::Result {
        let side = match f.align() {
            Some(Alignment::Left) => "left",
            Some(Alignment::Right) => "right",
            Some(Alignment::Center) => "middle",
            None => "nowhere",
        };
        write!(
            f,
            "{side} {:?} {:?} {:?}",
            f.width(),
            f.fill(),
            f.precision()
        )?;
        write!(
            f,
            " {} {} {}",
            f.sign_plus(),
            f.sign_aware_zero_pad(),
            f.alternate()
        )
    }
}

/// A number in base three.
struct Threes(i64);
impl Display for Threes {
    fn fmt(&self, f: &mut Formatter<'_>) -> fmt::Result {
        let mut left = self.0.unsigned_abs();
        let mut digits = Vec::new();
        while left > 0 || digits.is_empty() {
            digits.push(char::from(b'0' + (left % 3) as u8));
            left /= 3;
        }
        let digits: String = digits.into_iter().rev().collect();
        f.pad_integral(self.0 >= 0, "0t", &digits)
    }
}

fn joined(parts: fmt::Arguments<'_>) -> String {
    let mut all = String::from("<");
    all.write_fmt(parts).unwrap();
    all + ">"
}

fn main() {
    let mut slate = Slate {
        room: 16,
        text: String::new(),
    };
    println!("{:?} {:?}", greet(&mut slate, "ada"), slate.text);
    println!("{:?} {:?}", greet(&mut slate, "grace"), slate.text);
    println!("{:?} {}", slate.write_str(""), slate.room);

    let mut text = String::new();
    greet(&mut text, "you").unwrap();
    greet_all(&mut text, &["a", "bc"]).unwrap();
    {
        let mut inset = Inset {
            to: &mut text,
            fresh: true,
        };
        greet(&mut inset, "inside").unwrap();
        write!(inset, "{:?}\n{}", Some(1), Grid(vec![vec![1, 2], vec![3]])).unwrap();
        let mut twice = Inset {
            to: &mut inset,
            fresh: false,
        };
        write!(&mut twice, "\n{}\n{}", 'x', "y\nz").unwrap();
    }
    println!("{text}");
    println!("{}", Grid(vec![vec![4], vec![]]));

    let mut some = String::new();
    println!("{:?} {:?}", write!(some, "{}", Picky(3)), some);
    println!("{:?}", write!(some, "{}", Picky(-3)));
    println!("{:?} {:?}", write!(some, "{:?}", Picky(-3)), Picky(4));
    println!("{:?} {}", fmt::Error, fmt::Error);
    println!(
        "{}",
        matches!(write!(some, "{:>4}", Picky(-1)), Err(fmt::Error))
    );
    panic::set_hook(Box::new(|_| {}));
    let said = panic::catch_unwind(|| Picky(-1).to_string()).unwrap_err();
    println!("{:?}", said.downcast_ref::<String>().map(|s| s.len() > 20));
    println!(
        "{}",
        panic::catch_unwind(|| format!("{}", Picky(-1))).is_err()
    );

    println!("{Asked} / {Asked:<4} / {Asked:*^+9.2} / {Asked:>#0$}", 7);
    println!(
        "[{}] [{:+}] [{:#}] [{:6}] [{:<6}] [{:#08}]",
        Threes(5),
        Threes(4),
        Threes(-9),
        Threes(2),
        Threes(-2),
        Threes(8)
    );

    let (a, b) = (1, "two");
    println!(
        "{} {}",
        joined(format_args!("{a}-{b:>5}")),
        joined(format_args!("plain"))
    );
    println!("{} {:?}", format_args!("{:?}", b), format_args!("{b}"));
    println!("{}", fmt::format(format_args!("{:03}", a)));
    let mut out = String::new();
    fmt::write(&mut out, format_args!("{a}{b}")).unwrap();
    println!("{out}");
}
