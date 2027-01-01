//! A stand-in for the crate `memchr`, which looks for bytes among bytes with
//! the processor's instructions for many at once: here it is one at a time.

pub mod memmem;

/// Where the first byte N is in HAYSTACK.
pub fn memchr(n: u8, haystack: &[u8]) -> Option<usize> {
    haystack.iter().position(|&byte| byte == n)
}

/// Where the first is that is either of two.
pub fn memchr2(n1: u8, n2: u8, haystack: &[u8]) -> Option<usize> {
    haystack.iter().position(|&byte| byte == n1 || byte == n2)
}

/// Where the first is that is any of three.
pub fn memchr3(n1: u8, n2: u8, n3: u8, haystack: &[u8]) -> Option<usize> {
    haystack.iter().position(|&byte| byte == n1 || byte == n2 || byte == n3)
}

/// Where the last byte N is in HAYSTACK.
pub fn memrchr(n: u8, haystack: &[u8]) -> Option<usize> {
    haystack.iter().rposition(|&byte| byte == n)
}

/// Where the last is that is either of two.
pub fn memrchr2(n1: u8, n2: u8, haystack: &[u8]) -> Option<usize> {
    haystack.iter().rposition(|&byte| byte == n1 || byte == n2)
}

/// Where the last is that is any of three.
pub fn memrchr3(n1: u8, n2: u8, n3: u8, haystack: &[u8]) -> Option<usize> {
    haystack.iter().rposition(|&byte| byte == n1 || byte == n2 || byte == n3)
}
