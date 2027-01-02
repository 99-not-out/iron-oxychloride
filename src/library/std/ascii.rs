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

// The trait that was asked for these before the types had them, which are what is
// called where it is in use.
#[std]
pub trait AsciiExt {
    type Owned;
    #[unsupported] fn is_ascii(&self) -> bool;
    #[unsupported] fn to_ascii_uppercase(&self) -> Self::Owned;
    #[unsupported] fn to_ascii_lowercase(&self) -> Self::Owned;
    #[unsupported] fn eq_ignore_ascii_case(&self, other: &Self) -> bool;
    #[unsupported] fn make_ascii_uppercase(&mut self);
    #[unsupported] fn make_ascii_lowercase(&mut self);
}
impl AsciiExt for u8 { type Owned = u8; }
impl AsciiExt for char { type Owned = char; }
impl AsciiExt for [u8] { type Owned = Vec<u8>; }
impl AsciiExt for str { type Owned = String; }
