// Giving a part of a variable a new value ends the loans that went through
// what was there. So a `&mut` that is kept in a field can be moved along
// what it refers to, as one that is kept in a variable can.

struct Cairn {
    stones: u32,
    next: Option<Box<Cairn>>,
}

fn trail(stones: &[u32]) -> Cairn {
    let mut first = Cairn { stones: stones[0], next: None };
    let mut last = &mut first;
    for &count in &stones[1..] {
        last.next = Some(Box::new(Cairn { stones: count, next: None }));
        last = last.next.as_mut().unwrap();
    }
    first
}

fn counted(first: &Cairn) -> Vec<u32> {
    let mut all = Vec::new();
    let mut at = Some(first);
    while let Some(cairn) = at {
        all.push(cairn.stones);
        at = cairn.next.as_deref();
    }
    all
}

// in a field of a struct that is the function's own
struct Walker<'a> {
    at: &'a mut Cairn,
    passed: usize,
}

fn to_the_end(mut walker: Walker<'_>) -> usize {
    while walker.at.next.is_some() {
        walker.at = walker.at.next.as_mut().unwrap();
        walker.at.stones += 1;
        walker.passed += 1;
    }
    walker.at.stones += 100;
    walker.passed
}

impl<'a> Walker<'a> {
    // and the reference handed back, when the walk is over
    fn last(mut self) -> &'a mut Cairn {
        while self.at.next.is_some() {
            self.at = self.at.next.as_mut().unwrap();
        }
        self.at
    }
}

// in a tuple, moved along by what a `match` found
fn emptied(first: &mut Cairn) -> u32 {
    let mut state = (first, 0);
    loop {
        state.1 += state.0.stones;
        state.0.stones = 0;
        match &mut state.0.next {
            Some(next) => state.0 = next,
            None => break,
        }
    }
    state.1
}

// a row that is written to from the front, what is left of it kept in a field
struct Ribbon<'a> {
    left: &'a mut [u8],
    cut: usize,
}

fn marked(mut ribbon: Ribbon<'_>, lengths: &[usize]) -> usize {
    for &length in lengths {
        for mark in 0..length {
            ribbon.left[mark] = b'a' + mark as u8;
        }
        ribbon.left = &mut ribbon.left[length..];
        ribbon.cut += length;
    }
    ribbon.left[0] = b'.';
    ribbon.cut
}

// and one that is only read
struct Reader<'a> {
    left: &'a [u8],
    words: Vec<&'a [u8]>,
}

fn words(text: &[u8]) -> Vec<String> {
    let mut reader = Reader { left: text, words: Vec::new() };
    while !reader.left.is_empty() {
        let end = reader.left.iter().position(|b| *b == b' ').unwrap_or(reader.left.len());
        let (word, rest) = reader.left.split_at(end);
        reader.words.push(word);
        reader.left = if rest.is_empty() { rest } else { &rest[1..] };
    }
    reader.words.iter().map(|w| String::from_utf8_lossy(w).to_string()).collect()
}

// what was lent through a field is lent still, when the field is something else
struct Survey<'a> {
    cairn: &'a mut Cairn,
    tallest: Option<&'a mut u32>,
}

fn surveyed(low: &mut Cairn, high: &mut Cairn) {
    let mut survey = Survey { cairn: low, tallest: None };
    survey.tallest = Some(&mut survey.cairn.stones);
    survey.cairn = high;
    survey.cairn.stones += 5;
    if let Some(stones) = survey.tallest {
        *stones += 70;
    }
}

// the same behind a `&mut`
fn passed_on<'a>(walker: &mut Walker<'a>, onto: &'a mut Cairn) {
    let stones = &mut walker.at.stones;
    walker.at = onto;
    *stones += 1000;
    walker.at.stones += 2000;
    walker.passed += 1;
}

// a pair of references that change places, and a part of each put back
struct Shift<'a> {
    from: &'a mut Vec<u32>,
    to: &'a mut Vec<u32>,
}

fn shifted(mut shift: Shift<'_>, turns: usize) -> u32 {
    for _ in 0..turns {
        for i in 0..shift.to.len() {
            shift.to[i] = shift.from[i] + shift.from[0];
        }
        std::mem::swap(&mut shift.from, &mut shift.to);
    }
    shift.from.iter().sum()
}

fn main() {
    let mut first = trail(&[3, 5, 8, 13]);
    println!("{:?}", counted(&first));

    let passed = to_the_end(Walker { at: &mut first, passed: 0 });
    println!("{} passed: {:?}", passed, counted(&first));

    Walker { at: &mut first, passed: 0 }.last().stones = 1;
    println!("{:?}", counted(&first));

    let total = emptied(&mut first);
    println!("{} stones taken: {:?}", total, counted(&first));

    let mut cloth = [b'-'; 8];
    let cut = marked(Ribbon { left: &mut cloth, cut: 0 }, &[2, 3]);
    println!("{} cut: {}", cut, String::from_utf8_lossy(&cloth));

    println!("{:?}", words(b"over the last ridge"));

    let mut low = trail(&[1]);
    let mut high = trail(&[2]);
    surveyed(&mut low, &mut high);
    println!("{:?} {:?}", counted(&low), counted(&high));

    let mut walker = Walker { at: &mut low, passed: 0 };
    passed_on(&mut walker, &mut high);
    println!("{} passed", walker.passed);
    println!("{:?} {:?}", counted(&low), counted(&high));

    let (mut odd, mut even) = (vec![1, 1, 2], vec![0, 0, 0]);
    println!("{}", shifted(Shift { from: &mut odd, to: &mut even }, 3));
    println!("{:?} {:?}", odd, even);
}
