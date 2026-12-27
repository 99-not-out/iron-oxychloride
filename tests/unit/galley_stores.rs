// A crate that does without the standard library. What it uses is in `core`
// and in `alloc`, and `alloc` has to be asked for by name: here it is, with
// the macros and the paths that such a crate writes out.
#![no_std]
#![forbid(unsafe_code)]

extern crate alloc;

use alloc::collections::BTreeMap;
use alloc::string::{String, ToString};
use alloc::vec::Vec;
use alloc::{format, vec};
use core::cmp::Ordering;
use core::fmt;

pub struct Cask {
    what: String,
    gallons: u32,
}

impl fmt::Display for Cask {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{} gal of {}", self.gallons, self.what)
    }
}

pub fn stowed(casks: &[Cask]) -> BTreeMap<String, u32> {
    let mut all = BTreeMap::new();
    for cask in casks {
        *all.entry(cask.what.clone()).or_insert(0) += cask.gallons;
    }
    all
}

pub fn fullest(casks: &[Cask]) -> Option<&Cask> {
    casks.iter().max_by(|a, b| match a.gallons.cmp(&b.gallons) {
        Ordering::Equal => b.what.cmp(&a.what),
        other => other,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use alloc::borrow::ToOwned;

    fn casks() -> Vec<Cask> {
        vec![
            Cask { what: "water".to_owned(), gallons: 90 },
            Cask { what: "rum".to_owned(), gallons: 30 },
            Cask { what: "water".to_owned(), gallons: 60 },
            Cask { what: "lime juice".to_owned(), gallons: 90 },
        ]
    }

    #[test]
    fn a_cask_is_shown() {
        assert_eq!(casks()[1].to_string(), "30 gal of rum");
    }

    #[test]
    fn the_stores_are_added_up() {
        assert_eq!(format!("{:?}", stowed(&casks())), r#"{"lime juice": 90, "rum": 30, "water": 150}"#);
    }

    #[test]
    fn the_fullest_is_the_first_by_name() {
        assert_eq!(fullest(&casks()).map(|cask| cask.what.as_str()), Some("lime juice"));
        assert!(fullest(&[]).is_none());
    }

    #[test]
    fn core_and_alloc_are_named_in_full() {
        let mut names: alloc::vec::Vec<alloc::string::String> = alloc::vec::Vec::new();
        names.push(alloc::string::String::from("bosun"));
        names.push(core::primitive::str::to_uppercase("cook"));
        assert_eq!(core::cmp::max(names[0].len(), names[1].len()), 5);
        assert_eq!(core::mem::replace(&mut names[0], String::new()), "bosun");
        assert_eq!(core::u32::MAX.count_ones() + core::primitive::u8::MAX as u32, 287);
    }
}
