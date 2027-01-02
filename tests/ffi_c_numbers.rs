// The numbers of C are numbers of Rust's under other names.
use std::ffi::{c_char, c_double, c_float, c_int, c_long, c_longlong, c_schar, c_short};
use std::ffi::{c_uchar, c_uint, c_ulong, c_ulonglong, c_ushort};
use std::mem::size_of;

#[repr(C)]
#[derive(Debug, Clone, Copy)]
struct Reading {
    depth: c_int,
    flags: c_uint,
    at: c_double,
}

fn sum(all: &[c_int]) -> c_long {
    all.iter().map(|&n| c_long::from(n)).sum()
}

fn main() {
    let reading = Reading {
        depth: -4,
        flags: 0x10,
        at: 1.5,
    };
    let depth: i32 = reading.depth;
    println!("{reading:?} {depth} {}", sum(&[1, 2, -7]));
    println!("{} {} {}", c_int::MAX, c_short::MIN, c_ushort::MAX);
    println!("{} {} {}", c_uchar::MAX, c_schar::MIN, c_ulonglong::MAX);
    let few: (c_float, c_longlong, c_ulong) = (0.5, -1, 2);
    println!("{few:?}");
    println!(
        "{} {} {}",
        size_of::<c_char>(),
        size_of::<core::ffi::c_long>(),
        size_of::<c_uint>()
    );
    println!("{}", b'a' as c_char as u8 as char);
}
