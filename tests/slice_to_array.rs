// A slice that is as long as an array is asked to be one: `try_into` copies it out, or
// says that it could not.

use std::convert::TryFrom;
use std::convert::TryInto;
use std::error::Error;

fn words(row: &[u8]) -> Vec<u16> {
    row.chunks(2).map(|pair| u16::from_le_bytes(pair.try_into().unwrap())).collect()
}

fn wide(row: &[u8]) -> Vec<u32> {
    let mut out = Vec::new();
    for at in 0..row.len() / 4 {
        out.push(u32::from_be_bytes(row[at * 4..at * 4 + 4].try_into().unwrap()));
    }
    out
}

fn first_pair(row: &[i64]) -> Result<[i64; 2], Box<dyn Error>> {
    let pair: [i64; 2] = row[..row.len().min(2)].try_into()?;
    Ok(pair)
}

fn corners(row: &[char]) -> Option<[char; 3]> {
    row.try_into().ok()
}

fn main() {
    let bytes = [0x34u8, 0x12, 0xff, 0x00, 0x01, 0x80, 0xcd, 0xab];
    println!("{:?}", words(&bytes));
    println!("{:?}", wide(&bytes));

    let mut quad: [u8; 4] = bytes[2..6].try_into().unwrap();
    quad[0] = 7;
    println!("{:?} {:?}", quad, &bytes[2..6]);

    let short: Result<[u8; 3], _> = bytes[..2].try_into();
    println!("{:?}", short);
    let long: Result<[u8; 3], _> = bytes[..4].try_into();
    let why = long.unwrap_err();
    println!("{} / {:?}", why, why);
    let none: Result<[u8; 0], _> = bytes[..0].try_into();
    println!("{:?}", none);

    println!("{:?} {}", first_pair(&[5, -6, 7]), first_pair(&[5]).unwrap_err());
    println!("{:?} {:?}", corners(&['a', 'b', 'c']), corners(&['a']));

    let from: [u8; 2] = <[u8; 2]>::try_from(&bytes[..2]).unwrap();
    let floats = vec![1.5f32, 2.5, 3.5];
    let three = <[f32; 3]>::try_from(&floats[..]).unwrap();
    println!("{:?} {:?} {}", from, three, <[f32; 2]>::try_from(&floats[..]).is_err());

    let names = vec![String::from("north"), String::from("south")];
    let both: [String; 2] = names.try_into().unwrap();
    println!("{} and {}", both[0], both[1]);
    let odd: Result<[u8; 2], Vec<u8>> = vec![1u8, 2, 3].try_into();
    println!("{:?}", odd);
    let given_back = odd.unwrap_err();
    println!("{}", given_back.len());

    let nested = [[1u8, 2], [3, 4], [5, 6]];
    let flat: Vec<u8> = nested.iter().flatten().copied().collect();
    let pairs: Vec<[u8; 2]> = flat.chunks_exact(2).map(|c| c.try_into().unwrap()).collect();
    println!("{:?} {}", pairs, pairs == nested);
}
