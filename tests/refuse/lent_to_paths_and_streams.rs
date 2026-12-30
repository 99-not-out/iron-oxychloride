// What a path, a buffer and a cursor hand back has on loan what the
// signature says: a `&Path` the text that it is a view of, a BufReader and a
// Cursor what they were made around.

use std::io::{BufRead, BufReader, BufWriter, Cursor, Write};
use std::path::{Path, PathBuf};

fn viewed_as_a_path() {
    let at;
    {
        let text = String::from("charts/north");
        at = Path::new(&text);
    }
    println!("{:?}", at);
}

fn a_part_of_one() {
    let mut at = PathBuf::from("charts/north");
    let name = at.file_name();
    at.push("ebb");
    println!("{:?}", name);
}

fn shown_later() {
    let shown;
    {
        let at = PathBuf::from("charts/north");
        shown = at.display();
    }
    println!("{}", shown);
}

fn written_around() {
    let mut kept = Vec::new();
    let mut out = BufWriter::new(&mut kept);
    kept.push(1);
    out.write_all(b"a").unwrap();
}

fn read_around() {
    let lines;
    {
        let bytes = vec![1u8];
        lines = BufReader::new(&bytes[..]);
    }
    println!("{:?}", lines.lines().count());
}

fn taken_out_again() {
    let back;
    {
        let bytes = vec![1u8];
        back = Cursor::new(&bytes).into_inner();
    }
    println!("{:?}", back);
}

fn main() {}
