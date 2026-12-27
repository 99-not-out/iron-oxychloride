// Rows of things: copies of them, copies into them, turning them round, two halves of
// one row that are changed at once, room made ahead of need, and what is behind a Box.

use std::iter::repeat_n;
use std::ops::{Deref, DerefMut};

#[derive(Debug, Clone, PartialEq)]
struct Bale {
    of: String,
    kilos: u32,
}

struct Tally(u32);

impl Clone for Tally {
    fn clone(&self) -> Tally {
        println!("copying {}", self.0);
        Tally(self.0)
    }
}

impl Drop for Tally {
    fn drop(&mut self) {
        println!("wiping {}", self.0);
    }
}

fn owned() {
    let hold: Vec<u32> = vec![12, 7, 30];
    let lent: &Vec<u32> = &hold;
    let mut copy = lent.to_owned();
    copy.push(4);
    println!("{:?} {:?}", hold, copy);
    let part: &[u32] = &hold[1..];
    let mut tail = part.to_owned();
    tail[0] = 70;
    tail.push(1);
    println!("{:?} {:?}", part, tail);
    let rows: &[Vec<bool>] = &[vec![true, false], vec![false]];
    let mut grid = rows.to_owned();
    grid[1].push(true);
    println!("{:?} {:?}", rows, grid);
    let bales = [Bale { of: String::from("wool"), kilos: 40 }];
    let mut shipped = bales.to_owned();
    shipped[0].kilos += 2;
    println!("{:?} {:?}", bales, shipped);
    let by_ref: &Bale = &bales[0];
    let mut another = by_ref.to_owned();
    another.of.push_str("len");
    println!("{} {}", by_ref.of, another.of);
    let weight = 3.5f64;
    let count = 9i128;
    println!("{} {} {}", weight.to_owned() * 2.0, count.to_owned() + 1, 'k'.to_owned());
    let names = vec!["flax", "hemp"];
    let again: Vec<&str> = names.to_owned();
    println!("{:?} {}", again, names.len());
    let floats: &Vec<f64> = &vec![0.5, 1.5];
    let scaled: Vec<f64> = floats.to_owned().into_iter().map(|x| x * 4.0).collect();
    println!("{:?}", scaled);
    let marks = [Tally(3)];
    let kept = marks.to_owned();
    println!("kept {}", kept[0].0);
}

fn copied_in() {
    let mut pegs = [0u32; 6];
    let fresh = [5u32, 6, 7];
    pegs[..3].copy_from_slice(&fresh);
    pegs[3..].copy_from_slice(&[1, 2, 3]);
    println!("{:?}", pegs);
    let mut block = [0u32; 4];
    let whole: &mut [u32; 4] = &mut block;
    whole.copy_from_slice(&pegs[1..5]);
    println!("{:?}", block);
    let mut bytes = vec![0u8; 5];
    bytes.copy_from_slice(b"twine");
    println!("{:?}", bytes);
    let mut names = vec![String::new(), String::new()];
    names.clone_from_slice(&[String::from("warp"), String::from("weft")]);
    names[0].push('s');
    println!("{:?}", names);
    let mut stock = vec![Bale { of: String::from("jute"), kilos: 1 }];
    let more = [Bale { of: String::from("sisal"), kilos: 8 }];
    stock.clone_from_slice(&more);
    stock[0].kilos = 9;
    println!("{:?} {:?}", stock, more);
    let mut slate = vec![Tally(1), Tally(2)];
    let chalk = [Tally(10), Tally(20)];
    slate.clone_from_slice(&chalk);
    println!("the slate has {} and {}", slate[0].0, slate[1].0);
}

fn turned() {
    let mut ring = [1, 2, 3, 4, 5, 6];
    ring.rotate_left(2);
    println!("{:?}", ring);
    ring.rotate_right(3);
    println!("{:?}", ring);
    ring.rotate_left(0);
    ring.rotate_right(6);
    println!("{:?}", ring);
    let mut spools = vec![String::from("red"), String::from("blue"), String::from("green")];
    spools.rotate_right(1);
    println!("{:?}", spools);
    spools[..2].rotate_left(1);
    println!("{:?}", spools);
    let mut none: Vec<u8> = Vec::new();
    none.rotate_left(0);
    println!("{:?}", none);
}

fn halves() {
    let mut looms = vec![3usize, 1, 4, 1, 5, 9];
    let (near, far) = looms.split_at_mut(2);
    near[0] += far[0];
    far[3] = near[1] * 10;
    far.swap(0, 1);
    println!("{:?} {:?}", near, far);
    println!("{:?}", looms);
    let mut pair = [String::from("up"), String::from("down")];
    let (first, second) = pair.split_at_mut(1);
    std::mem::swap(&mut first[0], &mut second[0]);
    first[0].push('!');
    println!("{:?}", pair);
    let (all, nothing) = looms.split_at_mut(6);
    all[5] = 0;
    println!("{} {}", all.len(), nothing.len());
    for loom in looms.split_at_mut(3).1.iter_mut() {
        *loom += 100;
    }
    println!("{:?}", looms);
}

fn room() {
    let mut yarn = String::from("ab");
    yarn.reserve(64);
    yarn.push_str("cd");
    println!("{} {}", yarn, yarn.capacity() >= 66);
    yarn.reserve_exact(3);
    yarn.shrink_to_fit();
    println!("{} {}", yarn, yarn.capacity() >= 4);
    let mut bobbins: Vec<u16> = Vec::new();
    bobbins.reserve(10);
    println!("{} {}", bobbins.capacity() >= 10, bobbins.len());
    bobbins.extend([1, 2, 3]);
    bobbins.reserve_exact(20);
    println!("{} {:?}", bobbins.capacity() >= 23, bobbins);
    bobbins.shrink_to_fit();
    println!("{} {:?}", bobbins.capacity() >= 3, bobbins);
    bobbins.shrink_to(1);
    bobbins.push(4);
    println!("{:?}", bobbins);
}

fn cloned_from() {
    let mut warp = vec![1.5f64, 2.5];
    let weft = vec![9.0f64, 8.0, 7.0];
    warp.clone_from(&weft);
    warp[0] = 0.0;
    println!("{:?} {:?}", warp, weft);
    let mut dye = String::from("woad");
    dye.clone_from(&String::from("madder"));
    println!("{}", dye);
    let mut ends = 4u8;
    ends.clone_from(&9);
    println!("{}", ends);
    let mut bale = Bale { of: String::from("silk"), kilos: 2 };
    let other = Bale { of: String::from("linen"), kilos: 30 };
    bale.clone_from(&other);
    bale.kilos += 1;
    println!("{:?} {:?}", bale, other);
    let mut maybe: Option<u32> = None;
    maybe.clone_from(&Some(6));
    println!("{:?}", maybe);
}

fn again() {
    let mut padded = vec![b'x'];
    padded.extend(std::iter::repeat_n(b'u', 3));
    println!("{:?}", padded);
    let dashes: String = std::iter::repeat_n('-', 5).collect();
    println!("{}", dashes);
    let rows: Vec<Vec<u8>> = std::iter::repeat_n(vec![0u8; 2], 3).collect();
    println!("{:?} {}", rows, std::iter::repeat_n(1.5f32, 0).count());
    let mut bells = std::iter::repeat_n("ding", 2);
    println!("{:?} {:?} {:?}", bells.next(), bells.next(), bells.next());
    println!("{}", repeat_n(7, 4).len());
    println!("{:?}", repeat_n(String::from("la"), 2).rev().collect::<Vec<_>>());
    let tallies: Vec<Tally> = repeat_n(Tally(5), 2).collect();
    println!("{} tallies", tallies.len());
    let unwanted = repeat_n(Tally(6), 0);
    println!("{} unwanted", unwanted.count());
}

fn escaped() {
    for mark in ['a', '\t', '\n', '\r', '\'', '"', '\\', ' ', '~', '\u{7f}', 'é', '\u{1F9F5}', '\0'] {
        print!("{} ", mark.escape_default());
    }
    println!();
    println!("{} {}", 'z'.escape_unicode(), '\n'.escape_unicode());
    let spelt: String = '\t'.escape_default().collect();
    println!("{} {}", spelt, spelt.len());
    println!("{}", format!("'{}' (a tab)", '\t'.escape_default()));
    println!("{:?}", 'é'.escape_default().collect::<Vec<char>>());
    println!("{}", "a\tb\"c'd\u{e9}".escape_default());
}

fn through() {
    let boxed: Box<Bale> = Box::new(Bale { of: String::from("cotton"), kilos: 11 });
    let inside: &Bale = boxed.deref();
    println!("{} {}", inside.of, inside.kilos);
    let by_ref = &boxed;
    println!("{}", by_ref.deref().kilos);
    let text = String::from("selvage");
    let view: &str = text.deref();
    let row = vec![2u8, 4, 6];
    let cells: &[u8] = row.deref();
    println!("{} {:?}", view, cells);
    let mut heavy = Box::new(5u32);
    *heavy.deref_mut() += 1;
    println!("{}", heavy);
    let mut list = vec![1, 2];
    list.deref_mut()[0] = 9;
    let mut word = String::from("loom");
    word.deref_mut().make_ascii_uppercase();
    println!("{:?} {}", list, word);
    let mut crate_of = Box::new(Bale { of: String::from("felt"), kilos: 1 });
    crate_of.deref_mut().kilos = 6;
    println!("{:?}", crate_of);
}

fn main() {
    owned();
    copied_in();
    turned();
    halves();
    room();
    cloned_from();
    again();
    escaped();
    through();
}
