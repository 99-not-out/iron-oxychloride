//! One type seen as another: by `mem::transmute`, and by a pointer that is cast.

use std::mem::{self, ManuallyDrop, MaybeUninit};
use std::slice;

#[repr(u8)]
#[derive(Clone, Copy, Debug, PartialEq)]
enum Suit {
    Clubs,
    Hearts = 4,
    Spades,
}

/// How a page of a ledger begins, as it is on the disk.
#[repr(C)]
#[derive(Clone, Copy, Debug, PartialEq)]
struct PageHead {
    mark: [u8; 2],
    lines: u16,
    total: i32,
    suit: Suit,
}

impl PageHead {
    fn from_bytes(bytes: &[u8]) -> Option<PageHead> {
        if bytes.len() < mem::size_of::<PageHead>() {
            return None;
        }
        Some(unsafe { bytes.as_ptr().cast::<PageHead>().read_unaligned() })
    }

    fn as_bytes(&self) -> &[u8] {
        let start = self as *const PageHead as *const u8;
        unsafe { slice::from_raw_parts(start, 9) }
    }
}

/// A name with no blanks in it: a `str` that something was asked of once.
#[repr(transparent)]
#[derive(Debug, PartialEq)]
struct Handle(str);

impl Handle {
    fn new(text: &str) -> Option<&Handle> {
        if text.contains(' ') {
            return None;
        }
        Some(unsafe { &*(text as *const str as *const Handle) })
    }

    fn shout(&self) -> String {
        self.0.to_uppercase()
    }
}

#[repr(transparent)]
struct Scores([u32]);

impl Scores {
    fn new(scores: &mut [u32]) -> &mut Scores {
        unsafe { &mut *(scores as *mut [u32] as *mut Scores) }
    }

    fn raise(&mut self) {
        self.0.iter_mut().for_each(|score| *score += 1);
    }
}

#[repr(C)]
#[derive(Clone, Copy, Debug)]
struct Colour {
    red: u8,
    green: u8,
    blue: u8,
}

/// The same as a pair of words, by other names.
#[repr(C)]
struct Couplet {
    first: String,
    second: String,
}

#[repr(C)]
#[derive(Debug)]
struct Verse {
    lines: [String; 2],
}

struct Shelf<'a> {
    label: &'a str,
}

/// Only for as long as the caller sees to it that the label is there.
unsafe fn for_longer<'a>(shelf: Shelf<'a>) -> Shelf<'static> {
    unsafe { mem::transmute::<Shelf<'a>, Shelf<'static>>(shelf) }
}

fn double(n: i32) -> i32 {
    n * 2
}

fn main() {
    println!("numbers");
    unsafe {
        println!(
            "{:#x} {}",
            mem::transmute::<f32, u32>(1.5),
            mem::transmute::<u32, f32>(0x40490fdb)
        );
        println!(
            "{} {}",
            mem::transmute::<u8, i8>(200),
            mem::transmute::<u8, bool>(1)
        );
        let four: [u8; 4] = mem::transmute(0x01020304u32.to_be());
        println!("{four:?} {}", mem::transmute::<[u8; 2], u16>([1, 2]));
        println!("{:?}", mem::transmute::<u32, char>(0x263a));
        let pairs: [[u8; 2]; 2] = mem::transmute([1u8, 2, 3, 4]);
        println!("{pairs:?}");
    }

    println!("an enum");
    unsafe {
        let suit: Suit = mem::transmute(4u8);
        println!("{suit:?} {}", mem::transmute::<Suit, u8>(Suit::Spades));
    }

    println!("a head");
    let bytes = [b'P', b'G', 3, 0, 0xfe, 0xff, 0xff, 0xff, 5, 0, 0, 0, 77];
    let head = PageHead::from_bytes(&bytes).unwrap();
    println!("{head:?} {}", PageHead::from_bytes(&bytes[..5]).is_none());
    println!("{:?}", head.as_bytes());
    println!(
        "{}",
        head == unsafe { mem::transmute_copy::<PageHead, PageHead>(&head) }
    );

    println!("wrappers");
    let handle = Handle::new("ada").unwrap();
    println!("{} {:?} {}", handle.shout(), handle, handle.0.len());
    println!("{}", Handle::new("a b").is_none());
    let mut scores = [1, 2, 3];
    Scores::new(&mut scores[1..]).raise();
    println!("{scores:?}");

    println!("colours");
    let sky = Colour {
        red: 90,
        green: 160,
        blue: 250,
    };
    let [red, green, blue]: [u8; 3] = unsafe { mem::transmute(sky) };
    println!("{red} {green} {blue}");
    let strip = [1u8, 2, 3, 4, 5, 6];
    let seen = unsafe { slice::from_raw_parts(strip.as_ptr() as *const Colour, 2) };
    println!("{seen:?}");
    let mut dots = [sky; 2];
    unsafe {
        let first = dots.as_mut_ptr() as *mut u8;
        *first.add(4) = 0;
    }
    println!("{:?}", dots[1]);

    println!("what is no number");
    let couplet = Couplet {
        first: "a".to_string(),
        second: "b".to_string(),
    };
    println!("{}", couplet.first.len() + couplet.second.len());
    let verse: Verse = unsafe { mem::transmute(couplet) };
    println!("{verse:?}");
    let owned = ManuallyDrop::new(vec![1, 2]);
    println!("{:?}", unsafe {
        mem::transmute_copy::<ManuallyDrop<Vec<i32>>, Vec<i32>>(&owned)
    });
    let filled = [MaybeUninit::new(7u16), MaybeUninit::new(8)];
    println!("{:?}", unsafe {
        mem::transmute::<[MaybeUninit<u16>; 2], [u16; 2]>(filled)
    });

    println!("for longer");
    let label = String::from("poetry");
    let shelf = unsafe { for_longer(Shelf { label: &label }) };
    println!("{}", shelf.label);
    let text: &'static str = unsafe { mem::transmute(label.as_str()) };
    println!("{text}");

    println!("pointers and functions");
    let n = 11;
    let pointer: *const i32 = unsafe { mem::transmute(&n) };
    println!("{}", unsafe { *pointer });
    let back: &i32 = unsafe { mem::transmute(pointer) };
    println!("{back}");
    let doubled: unsafe fn(i32) -> i32 = unsafe { mem::transmute(double as fn(i32) -> i32) };
    println!("{}", unsafe { doubled(21) });
}
