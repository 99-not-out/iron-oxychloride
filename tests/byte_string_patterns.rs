// A byte string as a pattern.
#[derive(Debug, PartialEq)]
enum Signal {
    Harbour,
    Storm(u8),
    Unknown(usize),
}

fn read(flags: &[u8]) -> Signal {
    match flags {
        b"" => Signal::Unknown(0),
        b"H" | b"HH" => Signal::Harbour,
        [b'S', force @ b'0'..=b'9'] => Signal::Storm(force - b'0'),
        b"S\xff\n" => Signal::Storm(255),
        other => Signal::Unknown(other.len()),
    }
}

macro_rules! starts {
    ($bytes:expr, $first:literal) => {
        match $bytes {
            $first => "exactly",
            _ => "no",
        }
    };
}

fn main() {
    for flags in [
        &b""[..],
        b"H",
        b"HH",
        b"S7",
        b"SS",
        &[b'S', 255, 10],
        b"longer",
    ] {
        println!("{:?}", read(flags));
    }
    let fixed = b"no";
    println!("{}", matches!(fixed, b"no"));
    let owned = vec![b'o', b'k'];
    println!(
        "{} {}",
        starts!(&owned[..], b"ok"),
        starts!(owned.as_slice(), b"on")
    );
    let maybe: Option<&[u8]> = Some(b"q");
    if let Some(b"q") = maybe {
        println!("one of an option's");
    }
    let (name, port) = (b"ab", 80);
    if let (b"ab", port) = (name, port) {
        println!("{port}");
    }
    let mut rest: &[u8] = b"0x1f";
    while let [first, tail @ ..] = rest {
        if let b"1f" = tail {
            println!("left at {}", *first as char);
        }
        rest = tail;
    }
}
