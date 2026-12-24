// Bytes into text, and what is said when they are not text.

use std::error::Error;
use std::str;

fn label(bytes: &[u8]) -> String {
    match str::from_utf8(bytes) {
        Ok(text) => format!("text {:?}", text),
        Err(e) => format!("up to {} then {:?}", e.valid_up_to(), e.error_len()),
    }
}

fn decode(bytes: Vec<u8>) -> Result<String, Box<dyn Error>> {
    let text = String::from_utf8(bytes)?;
    Ok(text.to_uppercase())
}

fn main() {
    // good bytes
    let plain = vec![b's', b'p', b'a', b'r'];
    println!("{:?}", String::from_utf8(plain.clone()));
    println!("{:?}", str::from_utf8(&plain));
    println!("{}", String::from_utf8_lossy(&plain));
    let accented = "na\u{ef}ve \u{2693} \u{1f30a}".to_string().into_bytes();
    println!("{} bytes: {:?}", accented.len(), accented);
    let back = String::from_utf8(accented.clone()).unwrap();
    println!("{} {} chars", back, back.chars().count());
    println!("{:?}", String::from_utf8(Vec::new()));
    println!("{:?}", str::from_utf8(b""));

    // bad ones: each has its own way of being wrong
    let cases: [(&str, &[u8]); 9] = [
        ("a stray continuation byte", &[b'a', 0x80, b'b']),
        ("a byte that starts nothing", &[b'a', b'b', 0xff]),
        ("cut short at the end", &[b'o', b'k', 0xe2, 0x82]),
        ("cut short in the middle", &[0xe2, 0x82, b'!', b'!']),
        ("an overlong form", &[0xc0, 0xaf]),
        ("another overlong form", &[b'x', 0xe0, 0x80, 0xaf]),
        ("a surrogate", &[0xed, 0xa0, 0x80]),
        ("past the last character", &[0xf4, 0x90, 0x80, 0x80]),
        ("four bytes, one missing", &[b'>', 0xf0, 0x9f, 0x8c]),
    ];
    for (what, bytes) in cases {
        println!("{}: {}", what, label(bytes));
        println!("    lossy {:?}", String::from_utf8_lossy(bytes));
        if let Err(e) = str::from_utf8(bytes) {
            println!("    {} / {:?}", e, e);
        }
    }

    // the error from a String keeps the bytes
    let broken = vec![b'h', b'u', b'l', b'l', 0xfe, b'!'];
    let failure = String::from_utf8(broken).unwrap_err();
    println!("{}", failure);
    println!("{:?}", failure);
    println!("{:?}", failure.as_bytes());
    let inner = failure.utf8_error();
    let copy = inner;
    println!("{} {:?} {:?}", inner.valid_up_to(), copy.error_len(), copy);
    let good = &failure.as_bytes()[..inner.valid_up_to()];
    println!("{:?}", str::from_utf8(good));
    let recovered: Vec<u8> = failure.into_bytes();
    println!("{:?} {:?}", recovered.len(), String::from_utf8_lossy(&recovered));

    // as an error like any other
    println!("{:?}", decode(vec![b'o', b'a', b'r']).map_err(|e| e.to_string()));
    match decode(vec![b'o', 0xc3]) {
        Ok(text) => println!("{}", text),
        Err(e) => println!("failed: {} / {:?}", e, e),
    }
    let checked: Result<&str, Box<dyn Error>> = str::from_utf8(&[0xc3, 0x28]).map_err(|e| e.into());
    println!("{}", checked.unwrap_err());

    // text to bytes and back again
    let mut bytes = String::from("tack").into_bytes();
    bytes.reverse();
    bytes.push(b'!');
    println!("{}", String::from_utf8(bytes).unwrap());
    let joined: Vec<u8> = [b"port".as_slice(), b" & ", b"starboard"].concat();
    println!("{}", str::from_utf8(&joined).unwrap().len());
}
