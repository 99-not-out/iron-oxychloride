// `Read::take` of a reader that is owned, lent, or only known to be one.
use std::fs::File;
use std::io::{self, BufRead, BufReader, Cursor, Read, Write};

fn word<R: Read>(from: &mut R, long: u64) -> io::Result<String> {
    let mut word = String::new();
    from.take(long).read_to_string(&mut word)?;
    Ok(word)
}

fn head<R: Read>(from: R, long: u64) -> Vec<u8> {
    let mut head = Vec::new();
    let n = from.take(long).read_to_end(&mut head).unwrap();
    assert_eq!(n, head.len());
    head
}

fn any(from: &mut dyn Read) -> usize {
    let mut row = [0; 8];
    from.take(3).read(&mut row).unwrap()
}

struct Ticker(u8);

impl Read for Ticker {
    fn read(&mut self, into: &mut [u8]) -> io::Result<usize> {
        let n = into.len().min(2);
        for slot in &mut into[..n] {
            *slot = self.0;
            self.0 += 1;
        }
        Ok(n)
    }
}

fn main() -> io::Result<()> {
    let mut tide = Cursor::new(b"ebbflowneap".to_vec());
    println!(
        "{} {} at {}",
        word(&mut tide, 3)?,
        word(&mut tide, 4)?,
        tide.position()
    );
    println!("{:?} {:?}", word(&mut tide, 40)?, word(&mut tide, 1)?);

    println!("{:?}", head(&b"spring"[..], 2));
    println!("{:?}", head(Ticker(5), 5));
    let mut ticker = Ticker(40);
    println!("{:?} then {}", head(&mut ticker, 3), ticker.0);
    println!("{}", any(&mut Cursor::new([1, 2, 3, 4, 5])));

    // what is left of it is known, and can be set again
    let mut some = Ticker(0).take(5);
    let mut row = [9; 4];
    println!("{} {:?} left {}", some.read(&mut row)?, row, some.limit());
    some.set_limit(1);
    println!("{} {:?} left {}", some.read(&mut row)?, row, some.limit());
    println!("{} {}", some.read(&mut row)?, some.get_ref().0);
    println!("next {}", some.into_inner().0);

    // lines of no more than so many bytes of it
    let mut lines = BufReader::new(Cursor::new("one\ntwo\nthree\n")).take(9);
    let mut line = String::new();
    while lines.read_line(&mut line)? > 0 {
        print!("[{}]", line.trim_end());
        line.clear();
    }
    println!();
    let rest: Vec<String> = Cursor::new("a\nb\nc")
        .take(3)
        .lines()
        .collect::<io::Result<_>>()?;
    println!("{:?}", rest);

    File::create("log")?.write_all(b"0123456789")?;
    let mut file = File::open("log")?;
    println!("{} {}", word(&mut file, 4)?, word(&mut file, 2)?);
    let mut copied = Vec::new();
    println!("{} {:?}", io::copy(&mut file.take(3), &mut copied)?, copied);
    let bytes: Vec<u8> = Ticker(1).take(4).bytes().map(|b| b.unwrap()).collect();
    println!("{:?}", bytes);

    // one that has an end inside a value is short of it
    let mut four = [0; 4];
    println!(
        "{:?}",
        Ticker(0)
            .take(3)
            .read_exact(&mut four)
            .map_err(|e| e.kind())
    );
    println!(
        "{:?} {:?}",
        Cursor::new([7, 8]).take(1),
        (&b"up"[..]).take(5)
    );
    Ok(())
}
