// collect() into a Result or an Option: everything, or the first thing that
// went wrong, with nothing after it looked at.

use std::num::{ParseFloatError, ParseIntError};

fn weights(crates: &[&str]) -> Result<Vec<u32>, ParseIntError> {
    crates.iter().map(|c| c.trim().parse::<u32>()).collect()
}

fn laden(crates: &[&str]) -> Result<u32, ParseIntError> {
    let each: Vec<u32> = crates.iter().map(|c| c.parse()).collect::<Result<_, _>>()?;
    Ok(each.iter().sum())
}

fn draughts(readings: &str) -> Result<Vec<f64>, ParseFloatError> {
    readings.split(';').map(str::trim).map(|r| r.parse::<f64>()).collect()
}

fn berths(codes: &str) -> Option<Vec<u32>> {
    codes.chars().map(|c| c.to_digit(10)).collect()
}

fn shouted(word: &str) -> Result<String, char> {
    word.chars()
        .map(|c| if c.is_ascii_alphabetic() { Ok(c.to_ascii_uppercase()) } else { Err(c) })
        .collect()
}

fn main() {
    println!("{:?}", weights(&["120", " 75", "310 "]));
    println!("{:?}", weights(&["120", "heavy", "-4", "310"]));
    println!("{:?}", weights(&[]));
    println!("{:?} {:?}", laden(&["8", "9", "25"]), laden(&["8", "", "25"]));
    println!("{:?}", draughts("2.5; 3.75 ;4"));
    println!("{:?}", draughts("2.5; deep; shallow"));
    println!("{:?} {:?} {:?}", berths("4071"), berths("40x1"), berths(""));
    println!("{:?} {:?}", shouted("ahoy"), shouted("all hands"));

    // the first failure ends it: the rest are never parsed
    let mut looked_at = 0;
    let cargo = ["11", "22", "x3", "44", "y5"];
    let parsed: Result<Vec<u8>, _> = cargo
        .iter()
        .map(|c| {
            looked_at += 1;
            c.parse::<u8>()
        })
        .collect();
    println!("{} {:?}", looked_at, parsed.is_err());

    let mut asked = 0;
    let ports = ["Fowey", "Looe", "", "Par"];
    let initials = ports
        .iter()
        .map(|p| {
            asked += 1;
            p.chars().next()
        })
        .collect::<Option<String>>();
    println!("{} {:?}", asked, initials);

    // with the names of the types written out, or left to follow
    let named = ["MV Ruby", "MV Opal"].iter().map(|n| n.strip_prefix("MV ")).collect::<Option<Vec<&str>>>();
    let unnamed: Option<Vec<_>> = ["MV Ruby", "SS Opal"].iter().map(|n| n.strip_prefix("MV ")).collect();
    println!("{:?} {:?}", named, unnamed);

    // a table: each row is all or nothing, and so is the whole
    let rows = ["3 4 5", "6 7", "8"];
    let table = rows
        .iter()
        .map(|row| row.split_whitespace().map(|w| w.parse::<u16>()).collect::<Result<Vec<_>, _>>())
        .collect::<Result<Vec<Vec<u16>>, _>>();
    println!("{:?}", table);
    let holed: Result<Vec<Vec<u16>>, String> = ["3 4", "6 seven", "8"]
        .iter()
        .map(|row| {
            let cells: Result<Vec<u16>, String> = row
                .split_whitespace()
                .map(|w| w.parse::<u16>().map_err(|_| format!("`{}` in `{}`", w, row)))
                .collect();
            cells
        })
        .collect();
    println!("{:?}", holed);

    // what comes out is an ordinary Vec
    let mut tons = weights(&["5", "1", "3"]).unwrap();
    tons.sort();
    tons.push(8);
    println!("{:?} {}", tons, tons.len());
}
