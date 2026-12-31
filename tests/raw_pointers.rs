// Raw pointers to one value: made from a reference, copied, compared, looked
// behind and written through; and null.

use std::ptr;

#[derive(Debug, Clone, PartialEq)]
struct Buoy {
    name: String,
    depth: u32,
    lit: bool,
}

#[derive(Debug, Clone, Copy, PartialEq)]
enum Signal {
    Silent,
    Flash { every: u8 },
}

struct Watch {
    seen: *const Buoy,
    count: *mut u32,
}

impl Watch {
    fn look(&mut self) -> bool {
        // (`count` is the caller's own, and the caller can read it afterwards)
        unsafe {
            *self.count += 1;
            (*self.seen).lit
        }
    }
}

fn deepest(of: *const Buoy, or: *const Buoy) -> *const Buoy {
    unsafe {
        if (*of).depth > (*or).depth {
            of
        } else {
            or
        }
    }
}

unsafe fn double(what: *mut u32) {
    unsafe { *what *= 2 }
}

fn find<'a>(all: &'a [Buoy], name: &str) -> *const Buoy {
    for one in all {
        if one.name == name {
            return one;
        }
    }
    ptr::null()
}

fn main() {
    // to a number: what is written through one is there for the others
    let mut depth = 7u32;
    let there = &mut depth as *mut u32;
    let again = there;
    unsafe {
        *there = 8;
        *again += 1;
        double(there);
        println!("{} {} {}", *there, *again, there == again);
    }
    println!("{depth}");

    // to a struct, and to a field of it
    let mut buoy = Buoy {
        name: String::from("fairway"),
        depth: 12,
        lit: false,
    };
    let whole: *mut Buoy = &mut buoy;
    let field = &mut buoy.depth as *mut u32;
    unsafe {
        (*whole).lit = true;
        *field -= 2;
        (*whole).name.push_str(" one");
        println!("{} {} {}", (*whole).name, (*whole).depth, (*field) + 1);
        let lent: &Buoy = &*whole;
        println!("{lent:?}");
        let changed: &mut Buoy = &mut *whole;
        changed.depth = 40;
        // all of it at once
        let before = (*whole).clone();
        *whole = Buoy {
            name: "outer".to_string(),
            ..before
        };
    }
    println!("{buoy:?}");

    // const and mut, back and forth
    let reading = whole as *const Buoy;
    let writing = reading as *mut Buoy;
    unsafe { (*writing).depth += 1 };
    println!(
        "{} {}",
        unsafe { (*reading).depth },
        reading == writing as *const Buoy
    );
    println!("{}", unsafe {
        (*reading.cast_mut()).depth + (*writing.cast_const()).depth
    });

    // two things that are alike are two things
    let other = buoy.clone();
    println!("{} {}", other == buoy, ptr::eq(&other, &buoy));
    println!("{} {}", ptr::eq(&buoy, reading), ptr::eq(&buoy, &buoy));
    println!("{}", unsafe { (*deepest(&buoy, &other)).depth });

    // null
    let nothing: *const Buoy = ptr::null();
    let nowhere: *mut u32 = ptr::null_mut();
    println!(
        "{} {} {}",
        nothing.is_null(),
        nowhere.is_null(),
        whole.is_null()
    );
    println!(
        "{:?} {:?}",
        unsafe { nothing.as_ref() },
        unsafe { reading.as_ref() }.map(|b| b.lit)
    );
    if let Some(depth) = unsafe { field.as_mut() } {
        *depth = 3;
    }
    println!("{} {}", buoy.depth, unsafe { nowhere.as_mut() }.is_none());

    // found, or not
    let all = vec![other, buoy];
    println!(
        "{} {}",
        find(&all, "outer").is_null(),
        find(&all, "inner").is_null()
    );
    println!("{}", ptr::eq(find(&all, "outer"), &all[0]));

    // kept in a struct
    let mut count = 0;
    let mut watch = Watch {
        seen: &all[1],
        count: &mut count,
    };
    let seen = (watch.look(), watch.look());
    println!("{seen:?} {count}");

    // to an enum, whose value is another object once it is changed
    let mut signal = Signal::Silent;
    let at: *mut Signal = &mut signal;
    unsafe {
        *at = Signal::Flash { every: 4 };
        if let Signal::Flash { every } = &mut *at {
            *every += 1;
        }
        println!("{:?} {}", *at, *at == Signal::Silent);
    }
    println!("{signal:?}");

    // to a pointer
    let mut place = &depth as *const u32;
    let to_that = &mut place as *mut *const u32;
    let five = 5;
    unsafe {
        print!("{} ", **to_that);
        *to_that = &five;
        println!("{} {}", **to_that, *place);
    }

    // to what is in a box, an array, a tuple
    let mut boxed = Box::new(1u8);
    let inside: *mut u8 = &mut *boxed;
    let mut pair = (1i8, [2i16, 3]);
    let first = &mut pair.0 as *mut i8;
    let last = &mut pair.1[1] as *mut i16;
    unsafe {
        *inside += 10;
        *first -= 2;
        *last *= -3;
    }
    println!("{boxed} {pair:?}");
}
