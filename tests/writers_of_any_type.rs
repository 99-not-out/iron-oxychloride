// A writer or a reader of the program's own that is generic: what `write!` and
// the library's functions ask of it is there for each type it is made of.

use std::io::{self, BufRead, Read, Write};

struct Shifted<T> {
    by: T,
    out: Vec<u8>,
}

impl<T: Copy + Into<u8>> Write for Shifted<T> {
    fn write(&mut self, bytes: &[u8]) -> io::Result<usize> {
        let by: u8 = self.by.into();
        self.out.extend(bytes.iter().map(|b| b + by));
        Ok(bytes.len())
    }
    fn flush(&mut self) -> io::Result<()> {
        Ok(())
    }
}

struct Through<F>(F, Vec<u8>);

impl<F: Fn(u8) -> u8> Write for Through<F> {
    fn write(&mut self, bytes: &[u8]) -> io::Result<usize> {
        for b in bytes {
            let b = (self.0)(*b);
            self.1.push(b);
        }
        Ok(bytes.len())
    }
    fn flush(&mut self) -> io::Result<()> {
        Ok(())
    }
}

struct Repeated<T>(T, usize);

impl<T: AsRef<[u8]>> Read for Repeated<T> {
    fn read(&mut self, into: &mut [u8]) -> io::Result<usize> {
        if self.1 == 0 {
            return Ok(0);
        }
        self.1 -= 1;
        let from = self.0.as_ref();
        into[..from.len()].copy_from_slice(from);
        Ok(from.len())
    }
}

fn main() -> io::Result<()> {
    let mut shifted = Shifted {
        by: 1u8,
        out: vec![],
    };
    write!(shifted, "ahoy {}", 7)?;
    println!("{}", String::from_utf8_lossy(&shifted.out));
    let mut shifted = Shifted {
        by: true,
        out: vec![],
    };
    writeln!(shifted, "HAL")?;
    println!("{:?}", shifted.out);

    let mut loud = Through(|b: u8| b.to_ascii_uppercase(), vec![]);
    write!(loud, "ahoy {}", 7)?;
    println!("{}", String::from_utf8_lossy(&loud.1));
    let turned: Box<dyn Fn(u8) -> u8> = Box::new(|b| b ^ 0x20);
    let mut turned = Through(turned, vec![]);
    turned.write_all(b"Keel")?;
    write!(turned, "{}", 'x')?;
    println!("{}", String::from_utf8_lossy(&turned.1));

    let mut text = String::new();
    Repeated("ab ", 3).read_to_string(&mut text)?;
    println!("{text:?}");
    let lines: Vec<String> = io::BufReader::new(Repeated(b"one\ntwo\n".to_vec(), 2))
        .lines()
        .collect::<Result<_, _>>()?;
    println!("{lines:?}");
    Ok(())
}
