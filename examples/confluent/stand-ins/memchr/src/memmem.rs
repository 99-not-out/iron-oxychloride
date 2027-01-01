//! Rows of bytes among bytes.

use std::borrow::Cow;

/// Looks for one row of bytes, in as many others as it is given.
#[derive(Clone, Debug)]
pub struct Finder<'n> {
    needle: Cow<'n, [u8]>,
}

impl<'n> Finder<'n> {
    pub fn new<B: ?Sized + AsRef<[u8]>>(needle: &'n B) -> Finder<'n> {
        Finder { needle: Cow::Borrowed(needle.as_ref()) }
    }

    pub fn into_owned(self) -> Finder<'static> {
        Finder { needle: Cow::Owned(self.needle.into_owned()) }
    }

    pub fn needle(&self) -> &[u8] {
        &self.needle
    }

    /// Where the first one begins in HAYSTACK.
    pub fn find(&self, haystack: &[u8]) -> Option<usize> {
        find(haystack, &self.needle)
    }
}

pub fn find(haystack: &[u8], needle: &[u8]) -> Option<usize> {
    let Some((&first, rest)) = needle.split_first() else {
        return Some(0);
    };
    let mut from = 0;
    while let Some(at) = crate::memchr(first, &haystack[from..]) {
        from += at + 1;
        if haystack[from..].starts_with(rest) {
            return Some(from - 1);
        }
    }
    None
}
