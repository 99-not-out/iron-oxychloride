// Matches that take every value of what they are given, in ways that are
// not plain to see: ranges that meet end to end, the two halves of `char`,
// constants that between them are all the variants of an enum, a variant
// that nothing can be, slices by their lengths. And patterns that cannot
// fail where one that could would be refused: in a `let`, a parameter, a
// `for`. rustc accepts all of it, and so must whoever checks that a `match`
// leaves nothing out.

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Side {
    Port,
    Starboard,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Sail {
    Jib,
    Main,
    Mizzen,
}

#[derive(Debug)]
enum Cargo {
    Empty,
    Crates(u8),
    Bulk { tonnes: u32, wet: bool },
}

// nothing is a Wreck: there is no value of it to match
enum Wreck {}

struct Mooring {
    berth: u8,
    paid: bool,
}

struct Fix(i32, bool);

struct Buoy;

#[derive(PartialEq, Eq)]
enum Only {
    One(u8, u8),
}

const LEFT: Side = Side::Port;
const RIGHT: Side = Side::Starboard;
const YES: bool = true;
const NO: bool = false;
const FORE: Sail = Sail::Jib;
const NOON: u8 = 12;
const NOBODY: Option<u8> = None;
const SOLO: Only = Only::One(1, 2);
const START: (bool, Side) = (true, Side::Port);

fn by_constant(side: Side) -> &'static str {
    match side {
        LEFT => "red",
        RIGHT => "green",
    }
}

fn by_two_constants(answer: bool) -> u8 {
    match answer {
        YES => 1,
        NO => 0,
    }
}

fn constant_and_variants(sail: Sail) -> u8 {
    match sail {
        FORE => 1,
        Sail::Main | Sail::Mizzen => 2,
    }
}

fn constant_in_a_range(hour: u8) -> &'static str {
    match hour {
        0..NOON => "morning",
        NOON => "noon",
        13..=u8::MAX => "afternoon",
    }
}

fn constant_of_an_option(found: Option<u8>) -> u8 {
    match found {
        NOBODY => 0,
        Some(n) => n,
    }
}

fn constant_of_a_pair(pair: (bool, Side)) -> u8 {
    match pair {
        START => 1,
        (true, Side::Starboard) => 2,
        (false, _) => 3,
    }
}

fn constant_of_one_variant(only: Only) -> u8 {
    match only {
        SOLO => 0,
        Only::One(a, b) => a + b,
    }
}

fn halves(level: u8) -> &'static str {
    match level {
        0..=127 => "low",
        128..=255 => "high",
    }
}

fn signs(drift: i8) -> i8 {
    match drift {
        i8::MIN..=-1 => -1,
        0 => 0,
        1.. => 1,
    }
}

fn every_i32(n: i32) -> u8 {
    match n {
        i32::MIN..=0 => 0,
        1..=i32::MAX => 1,
    }
}

fn pieces(n: u16) -> u8 {
    match n {
        0 => 0,
        1 | 2 | 3 => 1,
        4..=99 => 2,
        100..1000 => 3,
        1000..=65535 => 4,
    }
}

fn every_count(count: usize) -> u8 {
    match count {
        0 => 0,
        1.. => 1,
    }
}

fn every_offset(offset: isize) -> i8 {
    match offset {
        ..=-1 => -1,
        0 => 0,
        1.. => 1,
    }
}

fn every_u128(n: u128) -> u8 {
    match n {
        0..=9 => 0,
        10..=u128::MAX => 1,
    }
}

fn both_halves_of_char(c: char) -> u8 {
    match c {
        '\0'..='\u{d7ff}' => 1,
        '\u{e000}'..='\u{10ffff}' => 2,
    }
}

fn letters(c: char) -> u8 {
    match c {
        'a'..='z' | 'A'..='Z' => 1,
        '0'..='9' => 2,
        '\0'..='/' | ':'..='@' | '['..='`' | '{'..=char::MAX => 3,
    }
}

fn lights(pair: (bool, bool)) -> u8 {
    match pair {
        (true, true) => 3,
        (true, false) => 2,
        (false, true) => 1,
        (false, false) => 0,
    }
}

fn rigging(pair: (Sail, Side)) -> u8 {
    match pair {
        (Sail::Jib, _) => 1,
        (_, Side::Port) => 2,
        (Sail::Main, Side::Starboard) => 3,
        (Sail::Mizzen, Side::Starboard) => 4,
    }
}

fn deep(found: Option<Option<bool>>) -> u8 {
    match found {
        None => 0,
        Some(None) => 1,
        Some(Some(true)) => 2,
        Some(Some(false)) => 3,
    }
}

fn weigh(cargo: &Cargo) -> u32 {
    match cargo {
        Cargo::Empty => 0,
        Cargo::Crates(0) => 1,
        Cargo::Crates(1..) => 2,
        Cargo::Bulk { tonnes: 0, .. } => 3,
        Cargo::Bulk { wet: true, .. } => 4,
        Cargo::Bulk { tonnes, wet: false } => *tonnes,
    }
}

fn dues(mooring: &Mooring) -> u8 {
    match mooring {
        Mooring { paid: true, .. } => 0,
        Mooring { berth: 0..=9, paid: false } => 1,
        Mooring { berth, paid: false } => *berth,
    }
}

fn plot(fix: Fix) -> i32 {
    match fix {
        Fix(n @ i32::MIN..=-1, _) => -n,
        Fix(n @ 0.., true) => n,
        Fix(_, false) => 0,
    }
}

fn never_fails(sent: Result<u8, Wreck>) -> u8 {
    match sent {
        Ok(n) => n,
    }
}

fn perhaps_a_wreck(found: Option<Wreck>) -> u8 {
    match found {
        None => 0,
    }
}

// a match with no arms takes every Wreck there is
fn salvage(found: Option<Wreck>) -> u8 {
    match found {
        None => 1,
        Some(wreck) => match wreck {},
    }
}

fn crew(names: &[u8]) -> u8 {
    match names {
        [] => 0,
        [one] => *one,
        [first, .., last] => first + last,
    }
}

fn convoy(ships: &[bool]) -> u8 {
    match ships {
        [] => 0,
        [true, ..] => 1,
        [false] => 2,
        [false, .., true] => 3,
        [false, .., false] => 4,
    }
}

fn watches(bells: [bool; 2]) -> u8 {
    match bells {
        [true, _] => 1,
        [false, true] => 2,
        [_, false] => 3,
    }
}

fn ends(lit: [u8; 4]) -> u8 {
    match lit {
        [first, .., last] if first == last => 0,
        [first, ..] => first,
    }
}

fn hail(word: &str) -> u8 {
    match word {
        "ahoy" => 1,
        "avast" => 2,
        _ => 0,
    }
}

fn wind(force: f64) -> u8 {
    match force {
        f if f < 1.0 => 0,
        1.0..=4.0 => 1,
        _ => 2,
    }
}

fn lent(found: &Option<Side>) -> u8 {
    match found {
        &None => 0,
        &Some(Side::Port) => 1,
        Some(Side::Starboard) => 2,
    }
}

fn changed(found: &mut Option<u8>) -> u8 {
    match found {
        Some(n) => {
            *n += 1;
            *n
        }
        None => 0,
    }
}

fn boxed(found: Box<Option<bool>>) -> u8 {
    match *found {
        Some(true) => 2,
        Some(false) => 1,
        None => 0,
    }
}

fn compared(a: u8, b: u8) -> &'static str {
    match a.cmp(&b) {
        std::cmp::Ordering::Less => "less",
        std::cmp::Ordering::Equal => "equal",
        std::cmp::Ordering::Greater => "greater",
    }
}

fn guarded(level: u8, flood: bool) -> u8 {
    match level {
        n if flood => n,
        0 => 0,
        n @ 1..=9 if n % 2 == 0 => 1,
        1..=9 => 2,
        10.. => 3,
    }
}

fn alternatives(pair: (bool, Option<u8>)) -> u8 {
    match pair {
        (true, _) | (false, None) => 0,
        (false, Some(0 | 1)) => 1,
        (false, Some(n @ (2..=9 | 200..))) => n,
        (false, Some(10..=199)) => 2,
    }
}

fn afloat(buoy: Buoy) -> u8 {
    match buoy {
        Buoy => 1,
    }
}

fn nothing(unit: ()) -> u8 {
    match unit {
        () => 1,
    }
}

// patterns that cannot fail, where one that could would be refused

fn taken_apart(Mooring { berth, paid }: Mooring, (n, set): (u8, bool), Fix(x, _): Fix) -> u8 {
    berth + n + paid as u8 + set as u8 + x as u8
}

fn in_lets(sent: Result<u8, Wreck>, only: Only, pair: (u8, bool), lit: [u8; 3], both: Result<u8, u8>) -> u8 {
    let Ok(n) = sent;
    let Only::One(a, b) = only;
    let (0..=255, set) = pair;
    let [first, .., last] = lit;
    let (Ok(v) | Err(v)) = both;
    let Buoy = Buoy;
    let () = ();
    let &(m, _) = &pair;
    let (LEFT | RIGHT) = Side::Port;
    n + a + b + set as u8 + first + last + v + m
}

fn in_loops(pairs: &[(u8, bool)], fixes: Vec<Fix>) -> i32 {
    let mut sum = 0;
    for (n, set) in pairs {
        sum += *n as i32 + *set as i32;
    }
    for &(n, _) in pairs {
        sum += n as i32;
    }
    for Fix(x, _) in fixes {
        sum += x;
    }
    for (i, Mooring { berth, .. }) in [Mooring { berth: 7, paid: true }].iter().enumerate() {
        sum += i as i32 + *berth as i32;
    }
    sum
}

fn in_closures(pairs: &[(u8, bool)]) -> u8 {
    let pick = |(n, _): (u8, bool)| n;
    let open = |Only::One(a, b): Only| a * b;
    pairs.iter().map(|&(n, set)| n + set as u8).sum::<u8>() + pick((3, true)) + open(Only::One(2, 5))
}

fn main() {
    println!("{} {}", by_constant(Side::Port), by_constant(Side::Starboard));
    println!("{} {}", by_two_constants(true), by_two_constants(false));
    println!("{} {}", constant_and_variants(Sail::Jib), constant_and_variants(Sail::Mizzen));
    println!("{} {} {}", constant_in_a_range(3), constant_in_a_range(12), constant_in_a_range(20));
    println!("{} {}", constant_of_an_option(None), constant_of_an_option(Some(9)));
    println!(
        "{} {} {}",
        constant_of_a_pair((true, Side::Port)),
        constant_of_a_pair((true, Side::Starboard)),
        constant_of_a_pair((false, Side::Port))
    );
    println!("{} {}", constant_of_one_variant(Only::One(1, 2)), constant_of_one_variant(Only::One(3, 4)));
    println!("{} {}", halves(127), halves(128));
    println!("{} {} {}", signs(-128), signs(0), signs(127));
    println!("{} {}", every_i32(i32::MIN), every_i32(i32::MAX));
    println!("{} {} {} {} {}", pieces(0), pieces(3), pieces(99), pieces(999), pieces(65535));
    println!("{} {}", every_count(0), every_count(usize::MAX));
    println!("{} {} {}", every_offset(isize::MIN), every_offset(0), every_offset(isize::MAX));
    println!("{} {}", every_u128(9), every_u128(u128::MAX));
    println!("{} {}", both_halves_of_char('\u{d7ff}'), both_halves_of_char('\u{e000}'));
    println!("{} {} {} {}", letters('q'), letters('Q'), letters('7'), letters('~'));
    println!("{} {} {} {}", lights((true, true)), lights((true, false)), lights((false, true)), lights((false, false)));
    println!(
        "{} {} {} {}",
        rigging((Sail::Jib, Side::Starboard)),
        rigging((Sail::Mizzen, Side::Port)),
        rigging((Sail::Main, Side::Starboard)),
        rigging((Sail::Mizzen, Side::Starboard))
    );
    println!("{} {} {} {}", deep(None), deep(Some(None)), deep(Some(Some(true))), deep(Some(Some(false))));
    for cargo in [
        Cargo::Empty,
        Cargo::Crates(0),
        Cargo::Crates(4),
        Cargo::Bulk { tonnes: 0, wet: false },
        Cargo::Bulk { tonnes: 5, wet: true },
        Cargo::Bulk { tonnes: 60, wet: false },
    ] {
        println!("{:?} weighs {}", cargo, weigh(&cargo));
    }
    println!(
        "{} {} {}",
        dues(&Mooring { berth: 40, paid: true }),
        dues(&Mooring { berth: 4, paid: false }),
        dues(&Mooring { berth: 40, paid: false })
    );
    println!("{} {} {}", plot(Fix(-8, false)), plot(Fix(8, true)), plot(Fix(8, false)));
    println!("{}", never_fails(Ok(6)));
    println!("{} {}", perhaps_a_wreck(None), salvage(None));
    println!("{} {} {}", crew(&[]), crew(&[4]), crew(&[1, 2, 3]));
    println!(
        "{} {} {} {} {}",
        convoy(&[]),
        convoy(&[true, false]),
        convoy(&[false]),
        convoy(&[false, true, true]),
        convoy(&[false, false])
    );
    println!("{} {} {}", watches([true, false]), watches([false, true]), watches([false, false]));
    println!("{} {}", ends([5, 0, 0, 5]), ends([5, 0, 0, 6]));
    println!("{} {} {}", hail("ahoy"), hail("avast"), hail("belay"));
    println!("{} {} {}", wind(0.5), wind(2.5), wind(9.0));
    println!("{} {} {}", lent(&None), lent(&Some(Side::Port)), lent(&Some(Side::Starboard)));
    let mut found = Some(4);
    println!("{} {:?} {}", changed(&mut found), found, changed(&mut None));
    println!("{} {} {}", boxed(Box::new(Some(true))), boxed(Box::new(Some(false))), boxed(Box::new(None)));
    println!("{} {} {}", compared(1, 2), compared(2, 2), compared(3, 2));
    println!(
        "{} {} {} {} {}",
        guarded(40, true),
        guarded(0, false),
        guarded(4, false),
        guarded(5, false),
        guarded(40, false)
    );
    println!(
        "{} {} {} {} {}",
        alternatives((true, Some(77))),
        alternatives((false, None)),
        alternatives((false, Some(1))),
        alternatives((false, Some(250))),
        alternatives((false, Some(50)))
    );
    println!("{} {}", afloat(Buoy), nothing(()));
    println!("{}", taken_apart(Mooring { berth: 2, paid: true }, (3, true), Fix(4, false)));
    println!("{}", in_lets(Ok(1), Only::One(2, 3), (4, true), [5, 6, 7], Err(8)));
    println!("{}", in_loops(&[(1, true), (2, false)], vec![Fix(10, true), Fix(20, false)]));
    println!("{}", in_closures(&[(1, true), (2, false)]));
}
