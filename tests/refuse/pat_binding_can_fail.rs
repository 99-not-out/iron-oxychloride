// A pattern that some value does not match may stand where there is
// somewhere else to go: in an `if let`, a `while let`, a `let ... else`, an
// arm of a `match`. Where there is nowhere else to go, it is refused: in a
// `let` with no `else`, in a parameter of a function or of a closure, and
// in a `for`. Every function here is refused once, but for the last, which
// is refused twice; pat_binding_can_fail.expected says where.

enum Signal {
    Flag(u8),
    Lamp { blinks: u8 },
    Silence,
}

struct Slip {
    number: u8,
    taken: bool,
}

fn first_berth(found: Option<u8>) -> u8 {
    let Some(n) = found;
    n
}

fn the_reply(sent: Result<u8, String>) -> u8 {
    let Ok(n) = sent;
    n
}

fn the_flag(signal: Signal) -> u8 {
    let Signal::Flag(n) = signal;
    n
}

fn a_free_slip(slip: Slip) -> u8 {
    let Slip { number, taken: false } = slip;
    number
}

fn the_origin(pair: (u8, bool)) -> bool {
    let (0, set) = pair;
    set
}

fn the_first(ships: &[u8]) -> u8 {
    let [first, ..] = ships;
    *first
}

fn a_small_number(count: u8) -> u8 {
    let small @ 0..=9 = count;
    small
}

fn lent(found: &Option<u8>) -> u8 {
    let Some(n) = found;
    *n
}

fn later(found: Option<u8>) -> u8 {
    let Some(n);
    n = 3;
    let _ = found;
    n
}

fn in_the_parameter(Some(n): Option<u8>) -> u8 {
    n
}

fn in_a_second_parameter(first: u8, (second, true): (u8, bool)) -> u8 {
    first + second
}

fn in_a_closure(found: Option<u8>) -> u8 {
    let open = |Some(n): Option<u8>| n;
    open(found)
}

fn in_a_loop(found: Vec<Option<u8>>) -> u8 {
    let mut sum = 0;
    for Some(n) in found {
        sum += n;
    }
    sum
}

fn in_a_loop_of_pairs(found: &[(u8, bool)]) -> u8 {
    let mut sum = 0;
    for (n, true) in found {
        sum += n;
    }
    sum
}

struct Harbour;

impl Harbour {
    fn admit(&self, Signal::Lamp { blinks }: Signal) -> u8 {
        blinks
    }
}

// these are no mistake: each has somewhere else to go, or matches whatever it is given
fn allowed(found: Option<u8>, pair: (u8, bool), slip: Slip, ships: [u8; 2]) -> u8 {
    let Some(n) = found else { return 0 };
    let (a, _) = pair;
    let Slip { number, .. } = slip;
    let [x, y] = ships;
    let (0..=255, set) = pair;
    if let (1, true) = pair {
        return 1;
    }
    let mut left = found;
    while let Some(m) = left {
        left = if m > 1 { Some(m - 1) } else { None };
    }
    n + a + number + x + y + set as u8
}

fn twice(found: Option<u8>, signal: Signal) -> u8 {
    let Some(n) = found;
    let Signal::Silence = signal;
    n
}

// a pattern in parentheses is where it is itself written, and alternatives
// are where the first of them is, or the `|` before it
fn in_parentheses(found: Option<Option<bool>>, pair: (u8, Option<u8>)) -> u8 {
    let (Some(None) | None) = found;
    let ((Some(1))) = pair.1;
    let (a, (Some(2) | None)) = pair;
    let (| Some(3) | None) = pair.1;
    for (Some(4) | None) in [pair.1] {}
    let take = |(Some(5) | None): Option<u8>| 0;
    a + take(None)
}

fn a_parameter_in_parentheses((Some(6) | None): Option<u8>) -> u8 {
    0
}

fn main() {
    println!("{}", in_parentheses(None, (1, None)));
    println!("{}", a_parameter_in_parentheses(None));
    println!("{}", first_berth(Some(1)));
    println!("{}", the_reply(Ok(1)));
    println!("{}", the_flag(Signal::Flag(1)));
    println!("{}", a_free_slip(Slip { number: 1, taken: false }));
    println!("{}", the_origin((0, true)));
    println!("{}", the_first(&[1]));
    println!("{}", a_small_number(3));
    println!("{}", lent(&Some(1)));
    println!("{}", later(Some(1)));
    println!("{}", in_the_parameter(Some(1)));
    println!("{}", in_a_second_parameter(1, (2, true)));
    println!("{}", in_a_closure(Some(1)));
    println!("{}", in_a_loop(vec![Some(1)]));
    println!("{}", in_a_loop_of_pairs(&[(1, true)]));
    println!("{}", Harbour.admit(Signal::Lamp { blinks: 2 }));
    println!("{}", allowed(Some(1), (1, true), Slip { number: 1, taken: true }, [1, 2]));
    println!("{}", twice(Some(1), Signal::Silence));
}
