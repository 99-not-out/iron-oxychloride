//! A module of the build script's own.

use std::path::Path;

pub fn read(file: &Path) -> Vec<(String, u32)> {
    let text = std::fs::read_to_string(file).expect("the script runs where its package is");
    text.lines()
        .filter(|line| !line.starts_with('#') && !line.is_empty())
        .map(|line| {
            let (place, depth) = line.split_once(' ').unwrap();
            (place.to_string(), depth.trim().parse().unwrap())
        })
        .collect()
}
