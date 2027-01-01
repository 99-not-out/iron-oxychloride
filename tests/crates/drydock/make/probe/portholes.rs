// (no rustc but a nightly one takes this)
#![feature(never_type)]

pub fn shut() -> Option<!> {
    None
}
