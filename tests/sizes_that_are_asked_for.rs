// `#[repr(packed)]` leaves no room between fields, and `#[repr(align(N))]`
// asks for more of it: what size_of and align_of say of both.

use std::mem::{align_of, size_of};

#[repr(packed)]
struct Close(u32, u8, u32);

#[repr(C, packed(2))]
struct Closer {
    wide: u64,
    byte: u8,
    half: u16,
}

#[repr(packed(4))]
#[derive(Clone, Copy, Debug, Default, PartialEq)]
struct Step {
    to: u32,
    on: u8,
}

#[repr(align(16))]
struct Roomy(u8);

#[repr(C, align(8))]
struct Lined {
    a: u8,
    b: u32,
    c: u8,
}

// (one that is aligned further already stays as it is)
#[repr(align(2))]
struct Already(u64, u8);

#[repr(align(64))]
enum Berth {
    Empty,
    Held(u32),
}

struct Holds {
    first: u8,
    roomy: Roomy,
    step: Step,
}

#[repr(packed)]
struct Generic<T>(T, u8);

fn both<T>() -> (usize, usize) {
    (size_of::<T>(), align_of::<T>())
}

fn main() {
    println!(
        "{:?} {:?} {:?}",
        both::<Close>(),
        both::<Closer>(),
        both::<Step>()
    );
    println!(
        "{:?} {:?} {:?}",
        both::<Roomy>(),
        both::<Lined>(),
        both::<Already>()
    );
    println!("{:?} {:?}", both::<Berth>(), both::<Holds>());
    println!(
        "{:?} {:?}",
        both::<Generic<u32>>(),
        both::<Generic<[u16; 3]>>()
    );
    println!("{:?} {:?}", both::<[Step; 3]>(), both::<Option<Roomy>>());

    let close = Close(1, 2, 3);
    println!("{}", { close.0 } + close.1 as u32 + { close.2 });
    let closer = Closer {
        wide: 1,
        byte: 2,
        half: 3,
    };
    println!(
        "{}",
        { closer.wide } + closer.byte as u64 + { closer.half } as u64
    );
    let mut steps = vec![Step::default(); 2];
    steps[1].to = 9;
    steps[1].on += 1;
    println!("{:?} {}", steps, steps[0] == steps[1]);
    let held = Holds {
        first: 1,
        roomy: Roomy(2),
        step: steps[1],
    };
    println!("{}", held.first + held.roomy.0 + held.step.on);
    let lined = Lined { a: 1, b: 2, c: 3 };
    println!("{}", lined.a as u32 + lined.b + lined.c as u32);
    for berth in [Berth::Empty, Berth::Held(4)] {
        println!("{}", if let Berth::Held(n) = berth { n } else { 0 });
    }
    println!("{}", Already(7, 1).0 + Already(7, 1).1 as u64);
}
