// std::str: what text has of its own, what is read from text, and what goes
// wrong with text. (What a trait gives it is with each trait.)

use crate::boxed::Box;
use crate::char::ParseCharError;
use crate::error::Error;
use crate::fmt::{Debug, Display};
use crate::num::{ParseFloatError, ParseIntError};
use crate::slice::SliceIndex;

pub trait FromStr { type Err; fn from_str(s: &str) -> Result<Self, Self::Err>; }

#[lisp = "utf8-error"]
pub struct Utf8Error;
#[lisp = "parse-bool-error"]
pub struct ParseBoolError;
// (what `chars` gives: an iterator, as every iterator is here, of chars)
#[lisp = "iter"]
pub struct Chars<'a>;

impl<'a> Chars<'a> {
    #[lisp = "iter-text-left"]
    pub fn as_str(&self) -> &'a str;
}

impl<'a> CharIndices<'a> {
    #[lisp = "iter-text-left"]
    pub fn as_str(&self) -> &'a str;
    #[lisp = "iter-offset"]
    pub fn offset(&self) -> usize;
}

implement!(Display, Debug, Clone, Copy, PartialEq, Eq for Utf8Error);
implement!(Display, Debug, Clone, PartialEq, Eq for ParseBoolError);
implement!(Error for Utf8Error, ParseBoolError);

macro_rules! read_from_text {
    ($failure:ty; $($number:ty),+) => {$(
        impl FromStr for $number { type Err = $failure; }
    )+};
}
read_from_text!(ParseIntError; u8, u16, u32, u64, u128, usize, i8, i16, i32, i64, i128, isize);
read_from_text!(ParseFloatError; f32, f64);
read_from_text!(ParseBoolError; bool);
read_from_text!(ParseCharError; char);

// What a method of text is given to look for. (Rust's own trait for it is not
// one that a program may name yet.)
trait Pattern {}

impl Pattern for char {}
impl Pattern for &str {}
impl Pattern for &&str {}
impl Pattern for &String {}
// any of these
impl Pattern for &[char] {}
impl<const N: usize> Pattern for [char; N] {}
impl<const N: usize> Pattern for &[char; N] {}
// any that a test says yes to: a closure or a function, lent or in a Box
impl<F: FnMut(char) -> bool> Pattern for F {}
impl<F: Fn(char) -> bool> Pattern for &F {}
impl<F: FnMut(char) -> bool> Pattern for &mut F {}
impl<F: FnMut(char) -> bool> Pattern for Box<F> {}
impl<F: Fn(char) -> bool> Pattern for &Box<F> {}
impl<F: FnMut(char) -> bool> Pattern for &mut Box<F> {}

// One that can be taken off both ends. What two of `aa` there are in `aaa`
// depends on the end that is begun at, so text is none.
#[diagnostic::on_unimplemented(
    message = "the trait bound `for<'a> StrSearcher<'a, '_>: DoubleEndedSearcher<'a>` is not satisfied",
    label = "the nightly-only, unstable trait `for<'a> DoubleEndedSearcher<'a>` is not implemented for `StrSearcher<'a, '_>`"
)]
trait FromBothEnds {}

impl FromBothEnds for char {}
impl FromBothEnds for &[char] {}
impl<const N: usize> FromBothEnds for [char; N] {}
impl<const N: usize> FromBothEnds for &[char; N] {}
impl<F: FnMut(char) -> bool> FromBothEnds for F {}
impl<F: Fn(char) -> bool> FromBothEnds for &F {}
impl<F: FnMut(char) -> bool> FromBothEnds for &mut F {}
impl<F: FnMut(char) -> bool> FromBothEnds for Box<F> {}
impl<F: Fn(char) -> bool> FromBothEnds for &Box<F> {}
impl<F: FnMut(char) -> bool> FromBothEnds for &mut Box<F> {}

#[lisp = "str-from-utf8"]
pub fn from_utf8(bytes: &[u8]) -> Result<&str, Utf8Error>;
// (checked all the same)
pub unsafe fn from_utf8_unchecked(bytes: &[u8]) -> &str { from_utf8(bytes).unwrap() }

impl Utf8Error {
    #[lisp = "utf8-error-valid-up-to"]
    pub fn valid_up_to(&self) -> usize;
    pub fn error_len(&self) -> Option<usize>;
}

impl str {
    #[lisp = "str-from-utf8"]
    pub fn from_utf8(bytes: &[u8]) -> Result<&str, Utf8Error>;
    pub unsafe fn from_utf8_unchecked(bytes: &[u8]) -> &str { from_utf8(bytes).unwrap() }

    #[lisp = "str-len"]
    pub fn len(&self) -> usize;
    pub fn is_empty(&self) -> bool;
    pub fn is_ascii(&self) -> bool;
    #[lisp = "str-bytes"]
    pub fn as_bytes(&self) -> &[u8];

    // the parts of it, one after the other
    #[lisp = "str-chars"]
    pub fn chars(&self) -> Chars<'_>;
    pub fn bytes(&self) -> impl Iterator<Item = u8> + '_;
    #[lisp = "str-char-indices"]
    pub fn char_indices(&self) -> impl Iterator<Item = (usize, char)> + '_;
    pub fn lines(&self) -> impl Iterator<Item = &str>;
    pub fn split_whitespace(&self) -> impl Iterator<Item = &str>;
    pub fn split<P: Pattern>(&self, by: P) -> impl Iterator<Item = &str>;
    pub fn rsplit<P: Pattern>(&self, by: P) -> impl Iterator<Item = &str>;
    pub fn splitn<P: Pattern>(&self, most: usize, by: P) -> impl Iterator<Item = &str>;
    pub fn rsplitn<P: Pattern>(&self, most: usize, by: P) -> impl Iterator<Item = &str>;
    // (what ends each piece is not in it, or is)
    pub fn split_terminator<P: Pattern>(&self, by: P) -> impl Iterator<Item = &str>;
    pub fn rsplit_terminator<P: Pattern>(&self, by: P) -> impl Iterator<Item = &str>;
    pub fn split_inclusive<P: Pattern>(&self, by: P) -> impl Iterator<Item = &str>;
    pub fn split_ascii_whitespace(&self) -> impl Iterator<Item = &str>;
    pub fn matches<P: Pattern>(&self, wanted: P) -> impl Iterator<Item = &str>;
    pub fn rmatches<P: Pattern>(&self, wanted: P) -> impl Iterator<Item = &str>;
    pub fn match_indices<P: Pattern>(&self, wanted: P) -> impl Iterator<Item = (usize, &str)>;
    pub fn rmatch_indices<P: Pattern>(&self, wanted: P) -> impl Iterator<Item = (usize, &str)>;
    #[lisp = "str-split-once"]
    pub fn split_once<P: Pattern>(&self, by: P) -> Option<(&str, &str)>;
    #[lisp = "str-rsplit-once"]
    pub fn rsplit_once<P: Pattern>(&self, by: P) -> Option<(&str, &str)>;
    #[lisp = "str-split-at"]
    pub fn split_at(&self, at: usize) -> (&str, &str);
    #[lisp = "str-split-at-mut"]
    pub fn split_at_mut(&mut self, at: usize) -> (&mut str, &mut str);
    pub fn split_at_checked(&self, at: usize) -> Option<(&str, &str)> {
        if self.is_char_boundary(at) { Some(self.split_at(at)) } else { None }
    }

    // a part of it, if it has one there
    pub fn get<I: SliceIndex<str>>(&self, part: I) -> Option<&I::Output>;
    pub fn get_mut<I: SliceIndex<str>>(&mut self, part: I) -> Option<&mut I::Output>;
    pub unsafe fn get_unchecked<I: SliceIndex<str>>(&self, part: I) -> &I::Output {
        self.get(part).unwrap()
    }
    // (to the bytes that the text is made of, which are there to be read)
    #[lisp = "text-start"]
    pub fn as_ptr(&self) -> *const u8;

    // where a char of it starts, or it ends: at a byte, and the nearest to one
    pub fn is_char_boundary(&self, at: usize) -> bool;
    pub fn floor_char_boundary(&self, at: usize) -> usize {
        let mut found = at.min(self.len());
        while !self.is_char_boundary(found) {
            found -= 1;
        }
        found
    }
    pub fn ceil_char_boundary(&self, at: usize) -> usize {
        let mut found = at.min(self.len());
        while !self.is_char_boundary(found) {
            found += 1;
        }
        found
    }

    // what is in it, and where
    #[lisp = "str-contains"]
    pub fn contains<P: Pattern>(&self, wanted: P) -> bool;
    #[lisp = "str-starts-with"]
    pub fn starts_with<P: Pattern>(&self, wanted: P) -> bool;
    #[lisp = "str-ends-with"]
    pub fn ends_with<P: Pattern>(&self, wanted: P) -> bool;
    #[lisp = "str-find"]
    pub fn find<P: Pattern>(&self, wanted: P) -> Option<usize>;
    #[lisp = "str-rfind"]
    pub fn rfind<P: Pattern>(&self, wanted: P) -> Option<usize>;

    // it without what is at its ends
    #[lisp = "str-trim"]
    pub fn trim(&self) -> &str;
    #[lisp = "str-trim-start"]
    pub fn trim_start(&self) -> &str;
    #[lisp = "str-trim-end"]
    pub fn trim_end(&self) -> &str;
    pub fn trim_matches<P: Pattern + FromBothEnds>(&self, unwanted: P) -> &str;
    pub fn trim_start_matches<P: Pattern>(&self, unwanted: P) -> &str;
    pub fn trim_end_matches<P: Pattern>(&self, unwanted: P) -> &str;
    // (the names that these two pairs had before)
    #[lisp = "str-trim-start"]
    pub fn trim_left(&self) -> &str;
    #[lisp = "str-trim-end"]
    pub fn trim_right(&self) -> &str;
    pub fn trim_left_matches<P: Pattern>(&self, unwanted: P) -> &str {
        self.trim_start_matches(unwanted)
    }
    pub fn trim_right_matches<P: Pattern>(&self, unwanted: P) -> &str {
        self.trim_end_matches(unwanted)
    }
    // (what is blank in ASCII, and no other char)
    pub fn trim_ascii(&self) -> &str;
    pub fn trim_ascii_start(&self) -> &str;
    pub fn trim_ascii_end(&self) -> &str;
    #[lisp = "str-strip-prefix"]
    pub fn strip_prefix<P: Pattern>(&self, prefix: P) -> Option<&str>;
    #[lisp = "str-strip-suffix"]
    pub fn strip_suffix<P: Pattern>(&self, suffix: P) -> Option<&str>;

    // new text that is made of it
    #[lisp = "str-replace"]
    pub fn replace<P: Pattern>(&self, from: P, to: &str) -> String;
    #[lisp = "str-replace"]
    pub fn replacen<P: Pattern>(&self, from: P, to: &str, most: usize) -> String;
    #[lisp = "str-repeat"]
    pub fn repeat(&self, times: usize) -> String;
    pub fn to_uppercase(&self) -> String;
    pub fn to_lowercase(&self) -> String;
    pub fn to_ascii_uppercase(&self) -> String;
    pub fn to_ascii_lowercase(&self) -> String;
    pub fn escape_default(&self) -> impl Iterator<Item = char> + '_;
    pub fn escape_debug(&self) -> impl Iterator<Item = char> + '_;
    pub fn escape_unicode(&self) -> impl Iterator<Item = char> + '_;
    pub fn encode_utf16(&self) -> impl Iterator<Item = u16> + '_;

    pub fn eq_ignore_ascii_case(&self, other: &str) -> bool;
    pub fn make_ascii_uppercase(&mut self);
    pub fn make_ascii_lowercase(&mut self);
}

iterators! {
    Bytes<'a> of u8;
    CharIndices<'a> of (usize, char);
    EncodeUtf16<'a> of u16;
    EscapeDebug<'a> of char;
    EscapeDefault<'a> of char;
    EscapeUnicode<'a> of char;
    Lines<'a> of &'a str;
    SplitWhitespace<'a> of &'a str;
    SplitAsciiWhitespace<'a> of &'a str;
    Split<'a, P> of &'a str;
    RSplit<'a, P> of &'a str;
    SplitN<'a, P> of &'a str;
    RSplitN<'a, P> of &'a str;
    SplitInclusive<'a, P> of &'a str;
    SplitTerminator<'a, P> of &'a str;
    RSplitTerminator<'a, P> of &'a str;
    Matches<'a, P> of &'a str;
    RMatches<'a, P> of &'a str;
    MatchIndices<'a, P> of (usize, &'a str);
    RMatchIndices<'a, P> of (usize, &'a str);
}
unsupported! {
    type LinesAny, Utf8Chunk, Utf8Chunks;
    fn from_utf8_mut, from_utf8_unchecked_mut;
}
#[alloc] #[unsupported] pub fn from_boxed_utf8_unchecked();
