// A macro of the standard library that is called with braces is a statement by itself, as a
// block is: it needs no `;`, and what comes after it is the next statement, whatever that
// begins with. Only a `.` or a `?` carries it on. Where a value is wanted it is an
// expression like any other.

fn loaves() -> Vec<u32> {
    vec! { 4, 6, 9 }
}

fn heaviest(trays: &[u32]) -> Option<u32> {
    let first = trays.first()?;
    println! { "the first tray holds {}", first }
    let most = vec! { *first, 1 }.into_iter().chain(trays.iter().copied()).max()?;
    Some(most)
}

fn main() {
    println! { "the oven is lit" }
    let trays = loaves();
    assert! { trays.len() == 3 }
    assert_eq! { trays[0], 4 }
    println! { "{} trays", trays.len() } println! { "the last holds {}", trays[2] }

    // what comes next begins with what could go on from a value, and does not
    let mut baked = 0;
    let count = &mut baked;
    let chill = 4;
    println! { "counting" }
    *count += trays[1];
    print! { "{} so far, ", count }
    (1..3).for_each(|rack| print!("rack {} ", rack));
    println! {}
    [trays[2], trays[1]].iter().for_each(|loaf| println!("{} cooling", loaf));
    assert_ne! { baked, 0 }
    -chill;
    debug_assert! { baked == 6, "baked {}", baked }
    &trays;

    // a `.` carries it on, and then it is an expression to its end
    vec! { 1, 2, 3 }.iter().for_each(|shelf| println!("shelf {}", shelf));
    format! { "{}-{}", trays[1], trays[2] }.chars().rev().for_each(|c| print!("{}", c));
    println! {};

    // where a value is wanted
    let label = format! { "{}/{}", trays[1], trays[2] };
    let longest = vec! { "rye", "spelt" }.iter().map(|name| name.len()).max();
    println! { "{} {:?} {:?}", label, longest, heaviest(&trays) };
    if trays.is_empty() { panic! { "no trays" } }
    match baked {
        6 => println! { "six" },
        _ => unreachable! { "not {}", baked },
    }
    let tins = { println! { "tins" } vec! { 2u8; 3 } };
    println! { "{:?}", tins }
}
