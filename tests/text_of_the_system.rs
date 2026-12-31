// An `OsString` that is not UTF-8: bytes in, bytes out.
use std::collections::HashSet;
use std::ffi::{OsStr, OsString};
use std::os::unix::ffi::{OsStrExt, OsStringExt};
use std::path::Path;

fn told(text: &OsStr) -> String {
    match text.to_str() {
        Some(text) => format!("text {text:?}"),
        None => format!(
            "bytes {:?}, about {:?}",
            text.as_bytes(),
            text.to_string_lossy()
        ),
    }
}

// `-nVALUE`: the value is whatever comes after the letter.
fn short_option(arg: OsString) -> Option<(char, OsString)> {
    let mut bytes = arg.into_vec();
    if bytes.len() < 2 || bytes[0] != b'-' {
        return None;
    }
    let value = bytes.split_off(2);
    Some((bytes[1] as char, OsString::from_vec(value)))
}

fn main() {
    let plain = OsString::from("føø");
    println!("{} {:?} {}", told(&plain), plain.as_bytes(), plain.len());
    let odd = OsString::from_vec(vec![b'a', 0xFF, b'b', 0xC3]);
    println!("{} {}", told(&odd), odd.len());
    println!("{odd:?}");
    println!("{:?}", odd.clone().into_string());
    println!("{:?}", plain.clone().into_string());
    println!("{}", OsStr::from_bytes(b"a\xffb\xc3") == odd);
    println!("{}", OsStr::from_bytes("føø".as_bytes()) == "føø");

    // two halves of one character, put together
    let mut whole = OsString::from_vec(vec![b'n', 0xC3]);
    println!("{:?}", whole.to_str());
    whole.push(OsStr::from_bytes(&[0xB8]));
    println!("{:?} {}", whole.to_str(), whole == "nø");
    println!("{:?}", whole.to_string_lossy());

    println!(
        "{:?}",
        short_option(OsString::from_vec(b"-n\xF0\x9F".to_vec()))
    );
    println!("{:?}", short_option("-nø1".into()));
    println!("{:?}", short_option("n".into()));
    let seen: HashSet<OsString> = [odd.clone(), plain, odd].into_iter().collect();
    println!("{}", seen.len());
    println!(
        "{:?}",
        OsStr::from_bytes(&[0xE2, 0x82, b'x', 0x80]).to_string_lossy()
    );
    println!("{}", OsStr::from_bytes(b"\xFF").is_empty());

    // no file has such a name in a directory that is not there
    let lost = OsStr::from_bytes(b"/no/such/place/\xff");
    println!(
        "{:?} {}",
        std::fs::read(lost).is_err(),
        Path::new(lost).exists()
    );
    println!("{:?}", std::fs::write(lost, "x").is_err());
    println!("{:?}", std::process::Command::new(lost).status().is_err());
}
