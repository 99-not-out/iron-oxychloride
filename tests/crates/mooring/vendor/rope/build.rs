//! Finds out what the rope is made for, and notes that it was asked.

use std::{env, fs, io::Write};

fn main() {
    println!("cargo::rerun-if-env-changed=ROPE_MADE_FOR");
    println!("cargo::rerun-if-changed=build.rs");
    println!("cargo::rerun-if-changed=../../ropeyard.txt");
    let made_for = env::var("ROPE_MADE_FOR").unwrap_or("10".to_string());
    println!("cargo::rustc-env=MADE_FOR={made_for}");
    println!("cargo::metadata=strands=3");
    if let Ok(log) = env::var("ROPE_LOG") {
        let mut log = fs::File::options()
            .create(true)
            .append(true)
            .open(log)
            .unwrap();
        writeln!(log, "{made_for}").unwrap();
    }
}
