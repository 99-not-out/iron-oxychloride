// Statics that are arrays or tuples, and lead back to themselves: the tables of
// a machine whose states are the tables that come next.

enum Then {
    Go(&'static [(char, Then)]),
    Count(&'static [(char, Then)]),
    Stop(&'static str),
}

static OUTSIDE: [(char, Then); 3] = [
    ('a', Then::Count(&WORD)),
    (' ', Then::Go(&OUTSIDE)),
    ('.', Then::Stop("full stop")),
];

static WORD: [(char, Then); 3] = [
    ('a', Then::Go(&WORD)),
    (' ', Then::Go(&OUTSIDE)),
    ('.', Then::Stop("full stop after a word")),
];

type Turn = (&'static str, Option<&'static Ring>);
struct Ring(&'static Turn);

static NORTH: Turn = ("north", Some(&Ring(&EAST)));
static EAST: Turn = ("east", Some(&Ring(&SOUTH)));
static SOUTH: Turn = ("south", Some(&Ring(&NORTH)));

// (read before it is there, and in no ring)
static ROWS: &[&[u8]] = &[&DEPTHS, &DEPTHS];
static DEPTHS: [u8; 3] = [4, 8, 15];

fn words(text: &str) -> (usize, &'static str) {
    let mut at: &'static [(char, Then)] = &OUTSIDE;
    let mut count = 0;
    for letter in text.chars() {
        let kind = if letter.is_alphabetic() { 'a' } else { letter };
        match at.iter().find(|(on, _)| *on == kind) {
            Some((_, Then::Go(next))) => at = next,
            Some((_, Then::Count(next))) => {
                count += 1;
                at = next;
            }
            Some((_, Then::Stop(why))) => return (count, why),
            None => return (count, "what is that?"),
        }
    }
    (count, "no end")
}

fn main() {
    println!("{:?}", words("the tide  turned."));
    println!("{:?}", words("slack ."));
    println!("{:?} {:?}", words("ebb"), words("low; high"));
    let mut turn = &NORTH;
    for _ in 0..4 {
        print!("{} ", turn.0);
        if let Some(ring) = turn.1 {
            turn = ring.0;
        }
    }
    println!("{}", std::ptr::eq(turn, &EAST));
    println!("{ROWS:?} {}", WORD.len());
}
