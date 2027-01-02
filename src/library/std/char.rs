// std::char: what a char has of its own, and what goes wrong when a char is
// made of something else. (What a trait gives a char is with each trait.)

use crate::error::Error;
use crate::fmt::{Debug, Display};

#[lisp = "parse-char-error"]
pub struct ParseCharError;
#[lisp = "char-try-from-error"]
pub struct CharTryFromError;
#[lisp = "try-from-char-error"]
pub struct TryFromCharError;

implement!(Display, Debug, Clone, PartialEq, Eq for ParseCharError);
implement!(Display, Debug, Clone, Copy, PartialEq, Eq for CharTryFromError, TryFromCharError);
implement!(Error for ParseCharError, CharTryFromError, TryFromCharError);

pub const MAX: char;
pub const REPLACEMENT_CHARACTER: char;
pub fn from_u32(number: u32) -> Option<char>;
// (checked all the same)
pub unsafe fn from_u32_unchecked(number: u32) -> char { from_u32(number).unwrap() }
#[lisp = "char-from-digit"]
pub fn from_digit(digit: u32, radix: u32) -> Option<char>;

impl char {
    pub const MIN: char;
    pub const MAX: char;
    // how many bytes one takes at most, and how many u16
    pub const MAX_LEN_UTF8: usize;
    pub const MAX_LEN_UTF16: usize;
    // (what stands for what could not be read)
    pub const REPLACEMENT_CHARACTER: char;

    #[lisp = "decode-utf16"]
    pub fn decode_utf16<I: IntoIterator<Item = u16>>(units: I) -> DecodeUtf16<I::IntoIter>;

    // a char from its number, and from a digit in a base
    pub fn from_u32(number: u32) -> Option<char>;
    pub unsafe fn from_u32_unchecked(number: u32) -> char { from_u32(number).unwrap() }
    #[lisp = "char-from-digit"]
    pub fn from_digit(digit: u32, radix: u32) -> Option<char>;

    // the kind of char that it is
    pub fn is_alphabetic(self) -> bool;
    pub fn is_alphanumeric(self) -> bool;
    pub fn is_numeric(self) -> bool;
    pub fn is_uppercase(self) -> bool;
    pub fn is_lowercase(self) -> bool;
    pub fn is_whitespace(self) -> bool;
    pub fn is_control(self) -> bool;

    // the same, of the chars that are in ASCII
    pub fn is_ascii(&self) -> bool;
    pub fn is_ascii_alphabetic(&self) -> bool;
    pub fn is_ascii_digit(&self) -> bool;
    pub fn is_ascii_alphanumeric(&self) -> bool;
    pub fn is_ascii_uppercase(&self) -> bool;
    pub fn is_ascii_lowercase(&self) -> bool;
    pub fn is_ascii_whitespace(&self) -> bool;
    pub fn is_ascii_punctuation(&self) -> bool;
    pub fn is_ascii_control(&self) -> bool;
    pub fn is_ascii_hexdigit(&self) -> bool;
    pub fn is_ascii_graphic(&self) -> bool;

    // the digit that it is, in a base
    pub fn is_digit(self, radix: u32) -> bool;
    #[lisp = "char-to-digit"]
    pub fn to_digit(self, radix: u32) -> Option<u32>;

    // the other case of a letter of ASCII, and whether two are the same but for that
    #[lisp = "char-ascii-upcase"]
    pub fn to_ascii_uppercase(&self) -> char;
    #[lisp = "char-ascii-downcase"]
    pub fn to_ascii_lowercase(&self) -> char;
    pub fn eq_ignore_ascii_case(&self, other: &char) -> bool;
    pub fn make_ascii_uppercase(&mut self) { *self = self.to_ascii_uppercase(); }
    pub fn make_ascii_lowercase(&mut self) { *self = self.to_ascii_lowercase(); }

    // the other case, which may be several chars
    pub fn to_uppercase(self) -> impl Iterator<Item = char>;
    pub fn to_lowercase(self) -> impl Iterator<Item = char>;

    // how many bytes it is in a str
    pub fn len_utf8(self) -> usize;
    pub fn len_utf16(self) -> usize;
    // (written at the start of a row that is long enough)
    pub fn encode_utf8(self, room: &mut [u8]) -> &mut str;
    pub fn encode_utf16(self, room: &mut [u16]) -> &mut [u16];

    // as it would be written in a program
    pub fn escape_default(self) -> impl Iterator<Item = char>;
    pub fn escape_debug(self) -> impl Iterator<Item = char>;
    pub fn escape_unicode(self) -> impl Iterator<Item = char>;
}

iterators! {
    EscapeDebug<> of char;
    EscapeDefault<> of char;
    EscapeUnicode<> of char;
    ToLowercase<> of char;
    ToUppercase<> of char;
}

// UTF-16 read a char at a time: what stands alone of two halves is an Err.
#[lisp = "decode-utf16"]
pub fn decode_utf16<I: IntoIterator<Item = u16>>(units: I) -> DecodeUtf16<I::IntoIter>;
#[lisp = "decode-utf16-error"]
pub struct DecodeUtf16Error;
impl DecodeUtf16Error {
    pub fn unpaired_surrogate(&self) -> u16;
}
implement!(Display, Debug, Clone, PartialEq, Eq, Error for DecodeUtf16Error);
iterators! { DecodeUtf16<I> of Result<char, DecodeUtf16Error>; }

unsupported! { const UNICODE_VERSION; }
