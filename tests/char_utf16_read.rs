// UTF-16 read into chars, and halves of a pair that stand alone.
use std::char::{DecodeUtf16Error, REPLACEMENT_CHARACTER, decode_utf16};

fn read(units: &[u16]) -> Result<String, DecodeUtf16Error> {
    decode_utf16(units.iter().copied()).collect()
}

fn main() {
    let text = "a\u{1F6A2}é";
    let units: Vec<u16> = text.encode_utf16().collect();
    println!("{units:?} {:?}", read(&units));
    let torn = [0x61, 0xD83D, 0x62, 0xDEA2, 0xD83D, 0xD83D, 0xDEA2, 0xDBFF];
    for one in char::decode_utf16(torn) {
        match one {
            Ok(c) => print!("{c:?} "),
            Err(e) => print!("{:#x} ", e.unpaired_surrogate()),
        }
    }
    println!();
    let mended: String = decode_utf16(torn)
        .map(|r| r.unwrap_or(REPLACEMENT_CHARACTER))
        .collect();
    println!("{mended}");
    let e = read(&torn).unwrap_err();
    println!("{e} {e:?} {}", e.clone() == e);
    let why: Box<dyn std::error::Error> = e.into();
    println!("{why}");
}
