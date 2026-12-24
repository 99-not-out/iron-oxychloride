// Files too big to be moved in one piece: they are read and written in
// several, and nothing may be lost or doubled where the pieces meet.

use std::fs::{self, File};
use std::io::{self, BufRead, BufReader, Read, Write};

fn checksum(bytes: &[u8]) -> u64 {
    bytes.iter().fold(7u64, |sum, byte| (sum * 31 + *byte as u64) % 1_000_000_007)
}

fn main() -> io::Result<()> {
    let pattern: Vec<u8> = (0..200_000u32).map(|i| (i * 7 % 251) as u8).collect();
    fs::write("big.bin", &pattern)?;
    let back = fs::read("big.bin")?;
    println!("{} {} {}", back.len(), checksum(&back), back == pattern);

    // some from the front, then all the rest
    let mut file = File::open("big.bin")?;
    let mut head = [0u8; 10];
    file.read_exact(&mut head)?;
    let mut rest = vec![head[9]];
    println!("{}", file.read_to_end(&mut rest)?);
    println!("{} {} {}", rest.len(), checksum(&rest), rest[1..] == pattern[10..]);

    // a File gives one read as much as there is room for
    let mut file = File::open("big.bin")?;
    let mut large = vec![0u8; 150_000];
    let got = file.read(&mut large)?;
    println!("{} {}", got, large[..got] == pattern[..got]);
    let more = file.read(&mut large)?;
    println!("{} {}", more, large[..more] == pattern[got..]);
    println!("{}", file.read(&mut large)?);

    // text whose characters fall across the places where the pieces meet
    let line = "naïve café – ünïcödé ✓\n";
    let text = line.repeat(9_000);
    fs::write("big.txt", &text)?;
    let read = fs::read_to_string("big.txt")?;
    println!("{} {} {}", read.len(), read.chars().count(), read == text);
    let mut slurped = String::from("> ");
    println!("{}", File::open("big.txt")?.read_to_string(&mut slurped)?);
    println!("{} {}", slurped.len(), slurped[2..] == text);
    let same = BufReader::new(File::open("big.txt")?)
        .lines()
        .filter(|l| l.as_ref().unwrap() == line.trim_end())
        .count();
    println!("{}", same);

    // copied, file to file
    println!("{}", fs::copy("big.txt", "copy.txt")?);
    println!("{}", fs::read_to_string("copy.txt")? == text);
    let mut from = File::open("big.bin")?;
    let mut to = File::create("copy.bin")?;
    println!("{}", io::copy(&mut from, &mut to)?);
    println!("{}", fs::read("copy.bin")? == pattern);

    // written a little at a time
    let mut out = File::create("dribs.bin")?;
    let mut at = 0;
    while at < pattern.len() {
        let end = (at + 7_777).min(pattern.len());
        out.write_all(&pattern[at..end])?;
        at = end;
    }
    println!("{} {}", fs::metadata("dribs.bin")?.len(), fs::read("dribs.bin")? == pattern);
    Ok(())
}
