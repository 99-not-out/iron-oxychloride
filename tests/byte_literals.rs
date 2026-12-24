// Byte strings and byte characters: text as the bytes it is made of.

const SIGNATURE: &[u8] = b"\x89KELP";
static TRAILER: &[u8; 3] = b"\r\n\0";

fn tally(bytes: &[u8]) -> u32 {
    let mut sum = 0;
    for b in bytes {
        sum += *b as u32;
    }
    sum
}

fn shout(bytes: &[u8]) -> Vec<u8> {
    bytes
        .iter()
        .map(|b| match b {
            b'a'..=b'z' => b - (b'a' - b'A'),
            other => *other,
        })
        .collect()
}

fn kind(byte: u8) -> &'static str {
    match byte {
        b'0'..=b'9' => "digit",
        b' ' | b'\t' | b'\n' => "gap",
        b'\\' | b'\'' | b'"' => "mark",
        0x80..=0xff => "high",
        _ => "other",
    }
}

fn main() {
    let plain = b"tide";
    println!("{:?} is {} long", plain, plain.len());
    println!("first {} last {}", plain[0], plain[plain.len() - 1]);
    println!("sum {}", tally(plain));

    // every escape a byte string has
    let escaped = b"a\tb\nc\\d\"e\'f\0g\x7f\xff";
    println!("{:?}", escaped);
    println!("{} bytes, sum {}", escaped.len(), tally(escaped));

    // a line that goes on, and one that does not
    let folded = b"reef \
                   knot";
    let broken = b"reef
knot";
    println!("{:?}", folded);
    println!("{:?}", broken);

    // raw ones keep their backslashes
    let raw = br"C:\charts\n";
    let hashed = br#"say "ahoy""#;
    println!("{:?} / {}", raw, raw.len());
    println!("{:?} / {}", hashed, hashed.len());

    let empty = b"";
    println!("{:?} {}", empty, empty.is_empty());

    println!("{:?} {:?}", SIGNATURE, TRAILER);
    println!("{}", SIGNATURE == b"\x89KELP");
    println!("{}", &SIGNATURE[1..] == "KELP".as_bytes());
    println!("{}", TRAILER.len());

    let loud = shout(b"mind the Gap, 9 fathoms");
    println!("{:?}", loud);
    println!("{}", loud == b"MIND THE GAP, 9 FATHOMS");

    for byte in [b'7', b' ', b'"', b'\\', b'\'', b'\xe9', b'k', b'\n', b'\x00'] {
        println!("{:>3} {}", byte, kind(byte));
    }

    let mut owned = b"buoy".to_vec();
    owned.push(b'!');
    owned[0] = b'B';
    println!("{:?} {}", owned, owned.len());
    let copy: [u8; 4] = *b"keel";
    println!("{:?}", copy);
    let slices: [&[u8]; 3] = [b"a", b"bc", b""];
    println!("{:?}", slices.iter().map(|s| s.len()).collect::<Vec<usize>>());
    println!("{}", b'A' as char);
    println!("{}", (b'a' + 2) as char);
}
