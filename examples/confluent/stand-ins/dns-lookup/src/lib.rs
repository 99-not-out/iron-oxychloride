//! A stand-in for the crate `dns-lookup`, which asks the system for the name
//! that an address has. `std` cannot ask that, so here the answer is always
//! that it is not known.

use std::error::Error;
use std::fmt;
use std::io;
use std::net::IpAddr;

#[derive(Debug)]
pub struct LookupError(IpAddr);

impl fmt::Display for LookupError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "the name of {} is not known", self.0)
    }
}

impl Error for LookupError {}

impl From<LookupError> for io::Error {
    fn from(error: LookupError) -> io::Error {
        io::Error::other(error)
    }
}

pub fn lookup_addr(addr: &IpAddr) -> Result<String, LookupError> {
    Err(LookupError(*addr))
}
