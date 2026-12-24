// How many bytes a value takes: std::mem::size_of_val, size_of and align_of.
// Nothing here is laid out in memory that way, so each answer is worked out
// from the type, the way rustc lays it out.

use std::mem;

struct Fix {
    lat: f64,
    lon: f64,
}

struct Leg {
    from: Fix,
    to: Fix,
    knots: f32,
    tacks: u8,
}

struct Tally(u8, u32, u16);

#[derive(Clone, Copy)]
enum Mark {
    Port,
    Starboard,
    Cardinal,
}

struct Buoy;

struct Hail<'a> {
    loud: bool,
    words: &'a str,
}

// as declared, the way C would have it: the padding stays
#[repr(C)]
struct Wire {
    flag: u8,
    count: u32,
    tail: u8,
}

struct Loose {
    flag: u8,
    count: u32,
    tail: u8,
}

#[repr(u16)]
enum Channel {
    Distress = 16,
    Marina = 80,
}

enum Range {
    Near = 1,
    Far = 70_000,
}

enum Below {
    Keel = -3,
    Waterline = 0,
}

enum Solo {
    Only,
}

fn bytes_of<T>(value: &T) -> usize {
    mem::size_of_val(value)
}

fn main() {
    // numbers: with a suffix, and with the type a bare literal falls back to
    let depth = 31;
    let draught = 2.4;
    println!(
        "numbers {} {} {} {} {} {} {} {}",
        mem::size_of_val(&9u8),
        mem::size_of_val(&9i16),
        mem::size_of_val(&depth),
        mem::size_of_val(&9u64),
        mem::size_of_val(&9i128),
        mem::size_of_val(&9usize),
        mem::size_of_val(&1.5f32),
        mem::size_of_val(&draught)
    );
    println!(
        "others {} {} {}",
        mem::size_of_val(&true),
        mem::size_of_val(&'k'),
        mem::size_of_val(&())
    );

    // structs: the fields, in whatever order wastes least
    let here = Fix { lat: 50.1, lon: -5.0 };
    let there = Fix { lat: 49.9, lon: -6.3 };
    println!("fix {} {}", mem::size_of_val(&here), mem::align_of_val(&here));
    let leg = Leg { from: here, to: there, knots: 6.5, tacks: 4 };
    println!("leg {} {}", mem::size_of_val(&leg), mem::align_of_val(&leg));
    println!("lats {} {}", leg.from.lat + leg.to.lat, leg.from.lon + leg.to.lon);
    println!("made {} at {}", leg.tacks, leg.knots);
    let tally = Tally(1, 70_000, 300);
    println!("tally {} of {}", mem::size_of_val(&tally), tally.0 as u32 + tally.1 + tally.2 as u32);
    println!("tuples {} {} {}", mem::size_of_val(&(1u8, 2u8)), mem::size_of_val(&(1u8, 2u32)),
             mem::size_of_val(&(1u16, 2u64, 3u8)));
    println!("nothing {} {}", mem::size_of_val(&Buoy), mem::size_of::<Buoy>());

    // arrays, and what a slice or a str borrows
    let soundings = [4u16, 9, 12, 7, 3, 3];
    let grid = [[0u8; 3]; 4];
    println!("arrays {} {} {}", mem::size_of_val(&soundings), mem::size_of_val(&grid),
             mem::size_of_val(&[0.5f64; 0]));
    println!("slice {} {}", mem::size_of_val(&soundings[2..]), mem::size_of_val(&soundings[..0]));
    println!("str {} {} {}", mem::size_of_val("mizzen"), mem::size_of_val("clé"), mem::size_of_val(""));

    // pointers: thin ones, and the wide ones that carry a length
    let name = String::from("Kittiwake");
    let log = vec![3u32, 1, 4];
    let boxed = Box::new(leg);
    let word: &str = &name;
    let part: &[u32] = &log[1..];
    println!(
        "pointers {} {} {} {} {} {}",
        mem::size_of_val(&name),
        mem::size_of_val(&log),
        mem::size_of_val(&boxed),
        mem::size_of_val(&word),
        mem::size_of_val(&part),
        mem::size_of_val(&&log)
    );
    println!("behind them {} {} {}", mem::size_of_val(&*boxed), mem::size_of_val(word),
             mem::size_of_val(part));
    let hail = Hail { loud: true, words: "ahoy" };
    println!("hail {} {} {}", mem::size_of_val(&hail), hail.loud, hail.words);

    // by name
    println!(
        "named {} {} {} {} {} {}",
        mem::size_of::<u32>(),
        mem::size_of::<Leg>(),
        mem::size_of::<[Fix; 3]>(),
        mem::size_of::<(char, bool)>(),
        mem::size_of::<&Leg>(),
        mem::size_of::<Vec<Leg>>()
    );
    println!(
        "aligned {} {} {} {} {}",
        mem::align_of::<u8>(),
        mem::align_of::<u16>(),
        mem::align_of::<Leg>(),
        mem::align_of::<Tally>(),
        mem::align_of::<[u32; 5]>()
    );

    // an enum without fields is its discriminant; an Option hides in a spare
    // value of what it holds, when there is one
    let mark = Mark::Cardinal;
    println!("mark {} {}", mem::size_of_val(&mark), mark as u8 + Mark::Port as u8 + Mark::Starboard as u8);
    println!(
        "options {} {} {} {} {} {} {} {}",
        mem::size_of::<Option<u8>>(),
        mem::size_of::<Option<u32>>(),
        mem::size_of::<Option<f64>>(),
        mem::size_of::<Option<bool>>(),
        mem::size_of::<Option<char>>(),
        mem::size_of::<Option<Mark>>(),
        mem::size_of::<Option<&Leg>>(),
        mem::size_of::<Option<Box<Fix>>>()
    );
    println!(
        "more options {} {} {} {} {}",
        mem::size_of::<Option<String>>(),
        mem::size_of::<Option<Fix>>(),
        mem::size_of::<Option<Hail>>(),
        mem::size_of::<Option<Option<&u8>>>(),
        mem::size_of::<Option<Option<u8>>>()
    );

    // #[repr(..)] has its say
    let wire = Wire { flag: 1, count: 2, tail: 3 };
    let loose = Loose { flag: 1, count: 2, tail: 3 };
    println!("repr {} {} {} {}", mem::size_of_val(&wire), mem::size_of_val(&loose),
             mem::align_of::<Wire>(), wire.flag as u32 + wire.count + wire.tail as u32
                 + loose.flag as u32 + loose.count + loose.tail as u32);
    println!(
        "discriminants {} {} {} {} {} {}",
        mem::size_of::<Channel>(),
        mem::size_of::<Range>(),
        mem::size_of::<Below>(),
        mem::size_of::<Solo>(),
        mem::size_of::<Option<Channel>>(),
        mem::size_of::<Option<Solo>>()
    );
    println!("{} {} {}", Channel::Distress as u16 + Channel::Marina as u16,
             Range::Near as u32 + Range::Far as u32, Below::Keel as i8 + Below::Waterline as i8 + Solo::Only as i8);

    // inside a generic function, the type is whatever it was called with
    println!("generic {} {} {}", bytes_of(&7u16), bytes_of(&boxed.from), bytes_of(&[1u8; 5]));
}
