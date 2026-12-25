// Does not compile: each function hands back, in more than one place, a
// reference to a variable of its own. rustc says so once for the variable --
// where the variable goes -- and once more for each such loan that is lent
// still where something could fail and unwind: a call, a check on a sum, the
// turn of a loop, the dropping of a value that has something to free.

// a String has something to free, and it is dropped where it goes
fn text_twice(wound: bool) -> &'static str {
    let dial = String::from("dial");
    if wound {
        return &dial;
    }
    &dial
}

// the spring is dropped while the wheel is lent
fn a_spring_made_after(wound: bool) -> &'static u32 {
    let wheel = 5u32;
    let spring = String::from("spring");
    if wound {
        return &wheel;
    }
    &wheel
}

// the wheel is gone by the time the spring is dropped
fn a_spring_made_before(wound: bool) -> &'static u32 {
    let spring = String::from("spring");
    let wheel = 5u32;
    if wound {
        return &wheel;
    }
    &wheel
}

fn said_in_between(wound: bool) -> &'static u32 {
    let wheel = 5u32;
    let first = &wheel;
    let second = &wheel;
    println!("{}", wound);
    if wound {
        return second;
    }
    first
}

fn nothing_in_between(wound: bool) -> &'static u32 {
    let wheel = 5u32;
    let first = &wheel;
    let second = &wheel;
    if wound {
        return second;
    }
    first
}

fn by_two_methods(wound: bool) -> &'static str {
    let dial = String::from(" dial ");
    if wound {
        return dial.as_str();
    }
    dial.trim()
}

fn three_ways_out(wound: bool, struck: bool) -> &'static u32 {
    let wheel = 5u32;
    if wound {
        return &wheel;
    }
    if struck {
        return &wheel;
    }
    &wheel
}

fn three_arms(wound: bool, struck: bool) -> &'static str {
    let dial = String::from("dial");
    match (wound, struck) {
        (true, _) => &dial[..1],
        (_, true) => &dial[1..],
        _ => &dial,
    }
}

fn a_loop_in_between(wound: bool) -> &'static u32 {
    let wheel = 5u32;
    let first = &wheel;
    let second = &wheel;
    let mut teeth = 0u32;
    loop {
        teeth += 1;
        if teeth > 3 {
            break;
        }
    }
    if wound {
        return second;
    }
    first
}

fn a_pair(wound: bool) -> (&'static u32, &'static u32) {
    let wheel = 5u32;
    let pair = (&wheel, &wheel);
    println!("{}", wound);
    pair
}

fn a_pair_at_once() -> (&'static u32, &'static u32) {
    let wheel = 5u32;
    (&wheel, &wheel)
}

fn boxed(wound: bool) -> &'static u32 {
    let wheel = Box::new(5u32);
    if wound {
        return &wheel;
    }
    &*wheel
}

fn a_sum_in_between(wound: bool) -> &'static u32 {
    let wheel = 5u32;
    let first = &wheel;
    let second = &wheel;
    let teeth = wound as u32 + 1;
    if teeth > 1 {
        return second;
    }
    first
}

fn main() {
    println!("{} {}", text_twice(true), by_two_methods(false));
    println!("{} {}", a_spring_made_after(true), a_spring_made_before(true));
    println!("{} {}", said_in_between(true), nothing_in_between(true));
    println!("{} {}", three_ways_out(true, false), three_arms(false, true));
    println!("{} {:?} {:?}", a_loop_in_between(true), a_pair(true), a_pair_at_once());
    println!("{} {}", boxed(true), a_sum_in_between(true));
}
