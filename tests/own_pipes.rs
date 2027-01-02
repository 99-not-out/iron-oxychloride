//! A pipe of the program's own, `std::io::pipe`: what is written at one end is
//! read at the other, here or in another program, and a reader is told of the
//! end when the last writer is gone.

use std::fs::File;
use std::io::{self, BufRead, BufReader, PipeReader, PipeWriter, Read, Write};
use std::os::fd::{AsRawFd, OwnedFd};
use std::process::Command;
use std::thread;

fn sent(mut to: PipeWriter, lines: &[&str]) -> io::Result<()> {
    for line in lines {
        writeln!(to, "{line}")?;
    }
    Ok(())
}

fn received(mut from: PipeReader) -> String {
    let mut all = String::new();
    from.read_to_string(&mut all).unwrap();
    all
}

fn main() -> io::Result<()> {
    let (mut reader, mut writer) = io::pipe()?;
    writer.write_all(b"down the speaking tube")?;
    let mut some = [0; 8];
    // (what is there is given, and no more is waited for)
    println!(
        "{} {:?}",
        reader.read(&mut some)?,
        std::str::from_utf8(&some).unwrap()
    );
    let mut more = [0; 64];
    println!("{}", reader.read(&mut more)?);
    println!("{}", reader.as_raw_fd() != writer.as_raw_fd());
    let shown = format!("{reader:?}").replace(&reader.as_raw_fd().to_string(), "the number");
    println!("{shown}\n{}", format!("{writer:#?}").replace(&writer.as_raw_fd().to_string(), "N"));
    drop(writer);
    println!("{} at the end", reader.read(&mut more)?);

    // a second writer keeps it open
    let (reader, writer) = io::pipe()?;
    let second = writer.try_clone()?;
    let listener = thread::spawn(move || {
        let lines: Vec<String> = BufReader::new(reader)
            .lines()
            .map(|line| line.unwrap())
            .collect();
        lines.join("/")
    });
    sent(writer, &["slow ahead", "slow ahead it is"])?;
    sent(second, &["stop"])?;
    println!("{}", listener.join().unwrap());

    // both ends given to another program
    let (from_here, mut to_there) = io::pipe()?;
    let (from_there, to_here) = io::pipe()?;
    let mut other = Command::new("tr")
        .args(["a-z", "A-Z"])
        .stdin(from_here)
        .stdout(to_here)
        .spawn()?;
    to_there.write_all(b"can you hear me\n")?;
    drop(to_there);
    print!("{}", received(from_there));
    println!("{}", other.wait()?.success());

    // one that nobody reads any more
    let (reader, mut writer) = io::pipe()?;
    drop(reader);
    println!("{:?}", writer.write(b"hello?").map_err(|e| e.kind()));

    // and as a File: it is none of the ordinary ones
    let (reader, writer) = io::pipe()?;
    let mut file = File::from(OwnedFd::from(writer));
    println!("{}", file.metadata()?.is_file());
    file.write_all(b"by way of a File")?;
    drop(file);
    let mut reader = PipeReader::from(OwnedFd::from(reader));
    println!("{}", io::read_to_string(&mut reader)?);
    println!("{}", io::read_to_string(&reader)?.is_empty());
    Ok(())
}
