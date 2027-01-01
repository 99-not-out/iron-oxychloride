#![cfg(not(feature = "drydock"))]
#![allow(dead_code)]

pub fn lift(tons: u32) -> String {
    format!("{tons} t up")
}

fn idle() {}
