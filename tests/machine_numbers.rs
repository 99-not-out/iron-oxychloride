// Numbers in local variables, constants, statics, closures and patterns. Each
// is of one type for as long as it lives, and the Lisp compiler is told which:
// so here they are shadowed by other types, left empty and filled in later,
// taken to the edges of their types, and shared with closures.

const SPINDLES: u64 = 0xFFFF_FFFF_FFFF_FFF0;
const HALF_OF_THEM: u64 = SPINDLES / 2;
const TWIST: f64 = 2.5;
const SLACK: i8 = -128;
const WARP: usize = 3;
static REED: i64 = -9_000_000_000;
static mut BOBBINS: u32 = 4_000_000_000;
static mut DRAFT: f64 = 0.5;

#[derive(Debug)]
struct Bolt {
    ells: u16,
    weight: f32,
}

struct Tag {
    cloth: &'static str,
    bolt: u16,
}

impl Drop for Tag {
    fn drop(&mut self) {
        println!("cut the {} tag off bolt {}", self.cloth, self.bolt);
    }
}

fn shadowed(start: u8) -> String {
    let n = start;
    let n = n as f64 / 4.0;
    let n = (n * 3.0) as i64 - 200;
    let said = format!("{}", n);
    let n = n as u64;
    let n = (n >> 40) as u16;
    format!("{} {}", said, n)
}

fn filled_later(fine: bool) -> f64 {
    let rate;
    let count: u32;
    if fine {
        rate = 1.5;
        count = 4;
    } else {
        rate = 0.25;
        count = 40;
    }
    rate * count as f64
}

fn at_the_edges() {
    let mut top = u64::MAX - 3;
    top += 2;
    top -= 1;
    let mut bottom = i64::MIN + 5;
    bottom -= 4;
    bottom += 1;
    let mut wide: u128 = 1 << 100;
    wide += u64::MAX as u128;
    let mut small: i8 = SLACK;
    small += 127;
    small *= -1;
    println!("{} {} {} {}", top, bottom, wide, small);
    let mut ends: u64 = 0;
    for thread in 250..=u8::MAX {
        let doubled: u16 = thread as u16 * 2;
        ends += doubled as u64;
    }
    let mut last = 0;
    for pick in (i64::MAX - 2)..=i64::MAX {
        last = pick;
    }
    println!("{} {}", ends, last);
    println!("{} {} {}", SPINDLES + 15, HALF_OF_THEM * 2 + 1, REED - i64::MAX / 2);
}

fn in_statics() {
    unsafe {
        BOBBINS += 200_000_000;
        BOBBINS /= 7;
        DRAFT = DRAFT * TWIST + 0.125;
        DRAFT /= 0.0;
        let bobbins = BOBBINS;
        let draft = DRAFT;
        println!("{} {}", bobbins, draft);
    }
}

fn in_closures() {
    let mut picks: u64 = u32::MAX as u64;
    let mut throw = |by: u64| {
        picks += by;
        picks * 2
    };
    let first = throw(1);
    let second = throw(u32::MAX as u64);
    picks += 1;
    let mut stretch = 1.0;
    let mut pull = |by: f64| stretch *= by;
    pull(1.5);
    pull(-0.5);
    let scale = |ells: u16, weight: f32| ells as f32 * weight;
    let widths: Vec<u32> = vec![4_000_000_000, 7, 290_000_000];
    let widest = widths.iter().fold(0, |best, width| if *width > best { *width } else { best });
    let total: u64 = widths.iter().map(|width| *width as u64).sum();
    // ranges that an iterator counts through, past where a word's worth of integer ends
    let top: Vec<u64> = (u64::MAX - 2..u64::MAX).map(|pick| pick / 2).collect();
    let bottom: Vec<i64> = (i64::MIN..i64::MIN + 3).rev().map(|pick| pick / 2).collect();
    let across: i128 = (-2i128..3).map(|pick| pick << 70).sum();
    let near: u64 = ((1u64 << 62) - 2..(1 << 62) + 2).map(|pick| pick & 7).sum();
    println!("{:?} {:?} {} {}", top, bottom, across, near);
    let longer: Vec<(usize, u32)> =
        widths.iter().enumerate().filter(|(at, width)| *at < 2 && **width > 5).map(|(at, width)| (at, *width / 2)).collect();
    println!("{} {} {} {} {}", first, second, picks, stretch, scale(12, 0.75));
    println!("{} {} {:?}", widest, total, longer);
}

fn in_patterns() {
    let (quotient, remainder) = (200u8 / 7, 200u8 % 7);
    let (sum, over) = 250u8.overflowing_add(10);
    let bolts = vec![Bolt { ells: 65_000, weight: 1.25 }, Bolt { ells: 40, weight: 0.5 }];
    let mut ells_in_all: u32 = 0;
    let mut heaviest = 0.0;
    for Bolt { ells, weight } in &bolts {
        ells_in_all += *ells as u32;
        if *weight > heaviest {
            heaviest = *weight;
        }
    }
    let mut stack = vec![3i64, -4_000_000_000_000, 5];
    let mut product: i64 = 1;
    while let Some(top) = stack.pop() {
        product *= top;
    }
    let found = bolts.iter().map(|bolt| bolt.ells).find(|ells| *ells < 100);
    let short = match found {
        Some(ells) if ells > 50 => ells * 2,
        Some(ells) => ells + 1,
        None => 0,
    };
    let lengths = [1.5f32, 2.25, -0.75];
    // a pattern that takes what needs dropping out of a variable, gives the
    // variable's name to something else, and takes a number out beside it
    let roll = (String::from("twill"), 300u16, -2.5f64);
    let (roll, ells, shrink) = roll;
    let order = Some((String::from("serge"), 65_535u16));
    if let Some((order, ells)) = order {
        println!("{} {} {} {} {}", roll, ells as u32 + 1, shrink * 2.0, order, ells);
    }
    println!("{}", ells * 2);
    // (and here the name that the number gets was the name of what it came out of)
    let ells = Some((Tag { cloth: "drill", bolt: 61_000 }, 40_000u16));
    if let Some((tag, ells)) = ells {
        println!("{} {}", tag.cloth, ells as u32 * 2);
    }
    let [first, .., third] = lengths;
    if let Some(&middle) = lengths.get(1) {
        println!("{} {} {}", first, middle, third);
    }
    println!("{} {} {} {} {} {} {} {}", quotient, remainder, sum, over, ells_in_all, heaviest, product, short);
}

fn lengthen(ells: &mut u32, by: &u32) -> u32 {
    *ells += *by;
    let now: &u32 = ells;
    *now / 2
}

fn borrowed() {
    let mut ells = 4_000_000_000u32;
    let by = 100_000_000;
    let doubled = lengthen(&mut ells, &by) as u64 + lengthen(&mut ells, &by) as u64;
    let through = &mut ells;
    *through -= 7;
    let seen: &u32 = through;
    let again = &*seen;
    let far = &&by;
    let mut weights = vec![0.5f64, 1.5, -2.25];
    for weight in weights.iter_mut() {
        *weight *= 2.0;
        let now: &f64 = weight;
        let twice = *now + *now;
        *weight = twice;
    }
    let lightest = weights.iter().fold(f64::INFINITY, |least, weight| if *weight < least { *weight } else { least });
    let mut spare = Some(60_000u16);
    if let Some(left) = spare.as_mut() {
        *left += 5_000;
        let read: &u16 = left;
        println!("{}", *read as u32 * 2);
    }
    // a closure that looks at a number is handed a &mut to one
    let peek = |ells: &u32| *ells / 1000;
    let mut bolt = 3_999_999_999u32;
    let lent = &mut bolt;
    *lent += 1;
    let peeked = peek(lent) + peek(&by);
    let halved: Vec<u32> = [lent].into_iter().map(|ells| *ells / 2).collect();
    println!("{} {:?}", peeked, halved);
    let pairs = vec![(1u8, 2.5f32), (200, -0.5)];
    let reach: f32 = pairs.iter().map(|&(count, each)| count as f32 * each).sum();
    let most = pairs.iter().map(|(count, _)| count).max();
    println!("{} {} {} {} {:?} {} {:?} {} {:?}", doubled, seen, again, **far + 1, weights, lightest, spare, reach, most);
}

fn in_loops() {
    let weights = vec![0.5f64, 1.5, -2.25, 8.0];
    let mut heavy = 0.0;
    for weight in weights.iter().rev() {
        heavy = heavy * 0.5 + *weight;
    }
    let mut dear: u32 = 0;
    for price in (1..=4u8).map(|ells| ells as u32 * 1_000_000_000) {
        dear = dear / 2 + price / 2;
    }
    let counts = vec![250u8, 3, 77, 250];
    let mut kept: u16 = 0;
    for count in counts.iter().copied().filter(|count| *count > 50) {
        kept += count as u16;
    }
    let mut longest: i64 = i64::MIN;
    for reach in [-5i64, i64::MIN + 1, -9_000_000_000] {
        if reach > longest {
            longest = reach;
        }
    }
    let mut halves: f32 = 0.0;
    for half in &[0.5f32, 0.25, 0.125] {
        halves += half;
    }
    let mut steps = Vec::new();
    for step in counts.iter().skip(1).step_by(2) {
        let twice = |by: u8| *step as u32 * by as u32;
        steps.push(twice(200));
    }
    println!("{} {} {} {} {} {:?}", heavy, dear, kept, longest, halves, steps);
}

fn in_vecs() {
    let mut grid = vec![[0u8; 3]; 2];
    grid[0][1] = 7;
    let mut pairs = vec![(0u32, 0.5f64); 3];
    pairs[1].0 = 9;
    pairs[2].1 *= 3.0;
    let mut rows = vec![vec![1i64; 2]; 2];
    rows[1][0] = -5;
    rows[0].push(i64::MAX);
    let mut flags = vec![false; 5];
    flags[2] = true;
    flags.push(true);
    let marks = vec!['x'; 3];
    let mut nothing: Vec<Option<u8>> = vec![None; 2];
    nothing[1] = Some(200);
    let none_yet: Vec<f32> = vec![1.5; 0];
    let mut big = vec![u64::MAX; 3];
    big[1] -= 1;
    println!("{:?} {:?} {:?}", grid, pairs, rows);
    println!("{:?} {:?} {:?} {:?} {:?}", flags, marks, nothing, none_yet, big);
}

fn rooted() {
    let under = (-4.0f64).sqrt();
    let single = (-1.0f32).sqrt();
    let nought = (-0.0f64).sqrt();
    println!("{} {} {} {} {}", under.is_nan(), single.is_nan(), 6.25f64.sqrt(), 2.25f32.sqrt(), nought);
    println!("{} {} {}", f64::INFINITY.sqrt(), under, (under + 1.0).sqrt().is_nan());
}

fn twice<T: Copy + std::ops::Add<Output = T>>(thread: T) -> T {
    let again = thread;
    let both = again + thread;
    both
}

fn converted() {
    let big = 3_000_000_000u32;
    let signed = big as i32;
    let gone_round = -1i64 as u64;
    let cut = 300i32 as u8;
    let floored = 3.99f64 as u8;
    let below = -1.5f64 as u8;
    let above = 1e20 as i32;
    let nothing = f64::NAN as i32;
    let single: f32 = 0.1;
    let mut singles: f32 = 0.0;
    for _ in 0..10 {
        singles += single;
    }
    let chosen = if signed < 0 { 2.5 } else { 7.5 };
    let counted = loop {
        break 7u16;
    };
    let matched = match cut {
        44 => 1u64 << 40,
        _ => 3,
    };
    let held = 250u8.saturating_add(10);
    let wrapped = 250u8.wrapping_add(10);
    let row = [0u8; WARP];
    let last = row.len() - 1;
    println!("{} {} {} {} {} {} {}", signed, gone_round, cut, floored, below, above, nothing);
    println!("{} {} {} {} {} {} {}", singles, chosen, counted, matched, held, wrapped, last);
    println!("{} {} {}", twice(2_000_000_000u32), twice(0.75), twice(-60i8));
}

fn main() {
    println!("{} {}", shadowed(255), shadowed(3));
    println!("{} {}", filled_later(true), filled_later(false));
    at_the_edges();
    in_statics();
    in_closures();
    in_patterns();
    borrowed();
    in_loops();
    in_vecs();
    rooted();
    converted();
}
