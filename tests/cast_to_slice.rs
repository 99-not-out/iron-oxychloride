// `as` between references: an array seen as a slice, a Vec as a slice, a String as a str,
// a thing as what it does, and a row with nothing in it, which has no other way of saying
// what it is a row of.

use std::fmt::Display;

trait Sounded {
    fn sound(&self) -> String;
    fn louder(&mut self) {}
}

struct Gong {
    strokes: u8,
}

impl Sounded for Gong {
    fn sound(&self) -> String {
        "bong ".repeat(self.strokes as usize).trim_end().to_string()
    }
    fn louder(&mut self) {
        self.strokes += 1;
    }
}

struct Whistle;

impl Sounded for Whistle {
    fn sound(&self) -> String {
        String::from("pheep")
    }
}

fn longest(words: &[&str]) -> Option<usize> {
    let mut best: Option<usize> = None;
    for (at, word) in words.iter().enumerate() {
        if best.map_or(true, |b| word.len() > words[b].len()) {
            best = Some(at);
        }
    }
    best
}

fn total(row: &[isize]) -> isize {
    row.iter().sum()
}

fn halve(row: &mut [u8]) -> usize {
    for cell in row.iter_mut() {
        *cell /= 2;
    }
    row.len()
}

fn shown<T: Display>(row: &[T]) -> String {
    row.iter().map(|x| x.to_string()).collect::<Vec<_>>().join("+")
}

macro_rules! cases {
    ($($name:ident: $given:expr, $want:expr;)*) => {
        $(
            let got = longest($given);
            println!("{}: {:?} {}", stringify!($name), got, got == $want);
        )*
    };
}

fn main() {
    cases! {
        none: &[] as &[&str], None;
        one: &["drum"], Some(0);
        some: &["fife", "tabor", "lute"] as &[&str], Some(1);
    }
    println!("{} {}", total(&[] as &[isize]), total(&[4isize, -9, 2] as &[isize]));
    println!("{}", halve(&mut [] as &mut [u8]));
    let mut cells = [9u8, 20, 31];
    println!("{} {:?}", halve(&mut cells as &mut [u8]), cells);
    let bytes = b"a" as &[u8];
    println!("{:?} {}", bytes, bytes.len());
    let pairs = (&[] as &[isize], &[] as &[isize]);
    println!("{:?} {}", pairs, pairs.0 == pairs.1);
    let wide = &[1.5f32, 2.5] as &[f32];
    println!("{}", shown(wide));
    let empty = &[] as &[String];
    println!("[{}] {}", shown(empty), empty.is_empty());

    let drums = vec![3u16, 5, 8];
    let as_row = &drums as &[u16];
    println!("{} {:?}", shown(as_row), as_row.first());
    let name = String::from("cymbal");
    let text = &name as &str;
    println!("{} {}", text, text.len());
    let mut bells = vec![String::from("treble"), String::from("tenor")];
    let ring = &mut bells as &mut [String];
    ring[0].push_str(" bell");
    ring.reverse();
    println!("{:?}", bells);

    let mut gong = Gong { strokes: 2 };
    {
        let thing = &mut gong as &mut dyn Sounded;
        thing.louder();
    }
    let heard = &gong as &dyn Sounded;
    println!("{}", heard.sound());
    let band = vec![Box::new(Gong { strokes: 1 }) as Box<dyn Sounded>, Box::new(Whistle) as Box<dyn Sounded>];
    for player in band.iter() {
        println!("{}", player.sound());
    }
    let same = &gong as &Gong;
    println!("{}", same.strokes);
    let number = &7u8 as &u8;
    println!("{}", *number as u32 + 1);
}
