// std::ascii: a byte as it may be written in a program.

pub fn escape_default(byte: u8) -> EscapeDefault {
    let digits = b"0123456789abcdef";
    let short = |letter: u8| vec![b'\\', letter];
    let written = match byte {
        b'\t' => short(b't'),
        b'\r' => short(b'r'),
        b'\n' => short(b'n'),
        b'\'' | b'"' | b'\\' => short(byte),
        0x20..=0x7e => vec![byte],
        _ => vec![b'\\', b'x', digits[(byte >> 4) as usize], digits[(byte & 15) as usize]],
    };
    written.into_iter()
}

iterators! { EscapeDefault<> of u8; }
