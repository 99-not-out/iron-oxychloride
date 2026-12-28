// Calls that go deep, and come back: as deep as the stack of rustc's program
// lets them go with room to spare, on the main thread and on one that the
// program starts.

use std::thread;

// one call for each fathom
fn sound(fathoms: u64) -> u64 {
    if fathoms == 0 {
        0
    } else {
        1 + sound(fathoms - 1)
    }
}

// two functions that call each other, with something to carry down and back
#[derive(Clone, Copy)]
struct Lead {
    weight: i64,
    marks: u32,
}

fn pay_out(lead: Lead, left: u32) -> i64 {
    if left == 0 {
        return lead.weight;
    }
    let heavier = Lead { weight: lead.weight + i64::from(left % 7), marks: lead.marks + 1 };
    haul_in(heavier, left - 1) - 1
}

fn haul_in(lead: Lead, left: u32) -> i64 {
    if left == 0 {
        return i64::from(lead.marks);
    }
    let lighter = Lead { weight: lead.weight - 1, marks: lead.marks + 1 };
    pay_out(lighter, left - 1) + 2
}

// a cable of links, one inside the other: what is derived for it goes down
// the cable a link at a time
#[derive(Debug, Clone, PartialEq)]
enum Cable {
    Link(u32, Box<Cable>),
    Anchor,
}

fn forge(count: u32) -> Cable {
    let mut cable = Cable::Anchor;
    for n in 0..count {
        cable = Cable::Link(n, Box::new(cable));
    }
    cable
}

fn links(cable: &Cable) -> u32 {
    match cable {
        Cable::Link(_, rest) => 1 + links(rest),
        Cable::Anchor => 0,
    }
}

fn main() {
    println!("{}", sound(100_000));
    println!("{}", pay_out(Lead { weight: 0, marks: 0 }, 30_000));

    let cable = forge(10_000);
    let twin = cable.clone();
    println!("{}", links(&cable));
    println!("{}", cable == twin);
    println!("{}", cable != forge(9_999));
    println!("{}", format!("{:?}", twin).len());
    drop(twin);
    drop(cable);
    drop(forge(50_000));
    println!("the cables are let go");

    // a thread that the program starts has less room than the main one, in
    // rustc's program: a quarter of it
    let watch = thread::spawn(|| sound(25_000) + links(&forge(8_000)) as u64);
    println!("{}", watch.join().unwrap());
}
