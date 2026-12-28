// What a thread of a scope is given, the thread keeps until the scope is
// over. These are the programs that the rule has nothing to say against:
// threads that are each lent a part of their own, references that are moved
// on once they have been given away, what the closure of the scope makes and
// hands over for good, and what was worked out of a thing before the thing
// is changed.

use std::collections::HashMap;
use std::thread;
use std::thread::{Scope, ScopedJoinHandle};

#[derive(Debug, Default)]
struct Hold {
    bales: Vec<u32>,
    casks: Vec<u32>,
    checked: u32,
}

struct Link {
    load: u32,
    next: Option<Box<Link>>,
}

struct Berth<'a> {
    at: &'a mut Vec<u32>,
    moves: u32,
}

struct Tally<'a> {
    from: &'a [u32],
    into: &'a mut u32,
}

static FATHOMS: [u32; 3] = [4, 9, 2];
const WINDS: [&str; 2] = ["veering", "backing"];

// Each thread has a part that no other touches.
fn each_its_own_part() {
    let mut hold = Hold::default();
    let manifest = vec![3u32, 8, 5, 6];
    thread::scope(|s| {
        s.spawn(|| hold.bales.extend(manifest.iter().filter(|n| *n % 2 == 1)));
        s.spawn(|| hold.casks.extend(manifest.iter().filter(|n| *n % 2 == 0)));
        hold.checked = manifest.len() as u32;
    });
    hold.bales.push(99);
    println!("{:?}", hold);

    let mut decks = [[0u8; 3]; 2];
    let mut pair = (0u32, String::new());
    let mut ends = [10u32, 20, 30, 40];
    thread::scope(|s| {
        let Hold { bales, casks, checked } = &mut hold;
        s.spawn(|| bales.clear());
        s.spawn(|| casks.push(1));
        s.spawn(|| *checked += 1);
        let [upper, lower] = &mut decks;
        s.spawn(|| upper[0] = 1);
        s.spawn(|| lower[2] = 2);
        s.spawn(|| pair.0 += 5);
        s.spawn(|| pair.1.push('z'));
        let (fore, aft) = ends.split_at_mut(2);
        s.spawn(|| fore[0] += 1);
        s.spawn(|| aft[1] += 1);
    });
    hold.checked += 1;
    println!("{:?} {:?} {:?} {:?}", hold, decks, pair, ends);
}

// Pieces of a vector, one to a thread: by a loop, by a closure, and by an
// iterator that is stepped by hand.
fn piece_by_piece() {
    let mut cargo = vec![1u32, 2, 3, 4, 5, 6, 7];
    thread::scope(|s| {
        for (nth, stack) in cargo.chunks_mut(3).enumerate() {
            s.spawn(move || {
                for crate_ in stack.iter_mut() {
                    *crate_ += 10 * nth as u32;
                }
            });
        }
    });
    println!("{:?}", cargo);
    thread::scope(|s| {
        for crate_ in cargo.iter_mut() {
            s.spawn(move || *crate_ *= 2);
        }
    });
    cargo.push(0);
    println!("{:?}", cargo);

    let mut flags = vec![String::from("a"), String::from("b")];
    thread::scope(|s| {
        let hands: Vec<_> = flags
            .iter_mut()
            .map(|flag| {
                s.spawn(move || {
                    flag.push('!');
                    flag.len()
                })
            })
            .collect();
        let lengths: Vec<usize> = hands.into_iter().map(|hand| hand.join().unwrap()).collect();
        println!("{:?}", lengths);
    });
    println!("{:?}", flags);

    thread::scope(|s| {
        let mut left = cargo.iter_mut();
        while let Some(crate_) = left.next() {
            s.spawn(move || *crate_ += 1);
        }
        let mut names = flags.iter().enumerate().peekable();
        while let Some((nth, flag)) = names.next() {
            let last = names.peek().is_none();
            s.spawn(move || assert!(flag.len() == 2 && (last || nth == 0)));
        }
    });
    let mut stacks = cargo.chunks_mut(3);
    thread::scope(|s| {
        if let Some(stack) = stacks.next() {
            s.spawn(move || stack[0] = 0);
        }
        if let Some(stack) = stacks.next_back() {
            s.spawn(move || stack[0] = 0);
        }
        for stack in stacks.by_ref() {
            s.spawn(move || stack[1] += 100);
        }
    });
    println!("{:?}", cargo);
}

// A reference that has been given to a thread is put to something else, and
// given again.
fn every_link(head: &mut Link) {
    thread::scope(|s| {
        let mut at = &mut *head;
        loop {
            let Link { load, next } = at;
            s.spawn(move || *load += 1);
            match next {
                Some(link) => at = &mut **link,
                None => break,
            }
        }
    });
}

fn moved_on() {
    let mut chain = Link {
        load: 1,
        next: Some(Box::new(Link { load: 5, next: Some(Box::new(Link { load: 9, next: None })) })),
    };
    every_link(&mut chain);
    let mut at = Some(&chain);
    while let Some(link) = at {
        print!("{} ", link.load);
        at = link.next.as_deref();
    }
    println!();

    let mut cargo = vec![1u32, 2, 3, 4, 5, 6, 7];
    thread::scope(|s| {
        let mut left: &mut [u32] = &mut cargo[..];
        while !left.is_empty() {
            let (one, others) = left.split_at_mut(1);
            s.spawn(move || one[0] *= 2);
            left = others;
        }
    });
    println!("{:?}", cargo);
    thread::scope(|s| {
        let mut left: &mut [u32] = &mut cargo;
        let mut size = 1;
        while !left.is_empty() {
            let taken = size.min(left.len());
            let (some, others) = std::mem::take(&mut left).split_at_mut(taken);
            s.spawn(move || some.iter_mut().for_each(|crate_| *crate_ += taken as u32));
            left = others;
            size += 1;
        }
    });
    println!("{:?}", cargo);
    thread::scope(|s| {
        let mut left: &[u32] = &cargo;
        while left.len() > 2 {
            let (two, others) = left.split_at(2);
            s.spawn(move || assert_eq!(two.len(), 2));
            left = others;
        }
        s.spawn(move || assert!(left.len() <= 2));
    });

    let mut north = vec![1u32];
    let mut south = vec![2u32];
    let mut west = vec![3u32];
    thread::scope(|s| {
        let mut quay = &mut north;
        s.spawn(move || quay.push(10));
        quay = &mut south;
        quay.push(20);
        let again = &mut *quay;
        s.spawn(move || again.push(21));
        quay = &mut west;
        s.spawn(move || quay.push(30));
    });
    println!("{:?} {:?} {:?}", north, south, west);
    thread::scope(|s| {
        let mut berth = Berth { at: &mut north, moves: 0 };
        let before = &mut *berth.at;
        s.spawn(move || before.push(11));
        berth.at = &mut south;
        berth.moves += 1;
        berth.at.push(22);
        assert_eq!(berth.moves, 1);
    });
    println!("{:?} {:?}", north, south);

    let mut rows = vec![vec![1u8, 2], vec![3], vec![4, 5, 6]];
    let mut longest = 0;
    thread::scope(|s| {
        let mut best: &Vec<u8> = &rows[0];
        for row in rows.iter() {
            if row.len() > best.len() {
                best = row;
            }
        }
        let measured = s.spawn(move || best.len());
        let mut pick = &rows[1];
        s.spawn(move || assert_eq!(pick.len(), 1));
        pick = &rows[2];
        s.spawn(move || assert_eq!(pick.len(), 3));
        longest = measured.join().unwrap();
    });
    rows.push(vec![]);
    println!("{} {}", longest, rows.len());
}

// What the closure of the scope makes, a thread may be given for good: by a
// closure that is `move`, and by one that is not but uses the thing up.
fn stowed(bales: Vec<u32>) -> usize {
    bales.len()
}

fn made_there_and_given_away() {
    let outside = vec![1u32, 2, 3];
    let total = thread::scope(|s| {
        let whole = vec![1u32, 2, 3];
        let two = (String::from("a"), String::from("b"));
        let items = vec![4u32, 5];
        let line = String::from("slack");
        let maybe = Some(String::from("neap"));
        let boxed = Box::new(vec![7u8]);
        let rows = vec![vec![1u8, 2], vec![3]];
        let found: Result<String, String> = Ok(String::from("fine"));
        let a = s.spawn(|| stowed(whole));
        let b = s.spawn(|| {
            drop(two.0);
            1
        });
        let c = s.spawn(|| items.into_iter().sum::<u32>() as usize);
        let d = s.spawn(|| (line + " water").len());
        let e = s.spawn(|| match maybe {
            Some(name) => name.len(),
            None => 0,
        });
        let f = s.spawn(|| {
            let inside = *boxed;
            inside.len()
        });
        let g = s.spawn(|| {
            let mut cells = 0;
            for row in rows {
                cells += row.len();
            }
            cells
        });
        let h = s.spawn(|| {
            let Ok(word) = found else { return 0 };
            word.len()
        });
        let i = s.spawn(|| a.join().unwrap() + b.join().unwrap());

        let half = outside.len() / 2;
        let fair = true;
        let wind = "veering";
        let both = (half, fair);
        let j = s.spawn(move || half + both.0 + fair as usize + wind.len());
        let k = s.spawn(move || outside[..half].len() + both.1 as usize);
        println!("{} {} {:?}", two.1, half, both);
        [c, d, e, f, g, h, i, j, k].into_iter().map(|hand| hand.join().unwrap()).sum::<usize>()
    });
    println!("{}", total);
}

// What was worked out of a thing owes it nothing: the thing may be changed
// when a thread has that.
fn worked_out_first() {
    let mut depths = vec![5u32, 3, 8];
    let mut names = vec![String::from("ash"), String::from("elm"), String::from("oak")];
    let mut by_name: HashMap<u8, String> = HashMap::from([(1, String::from("one")), (2, String::from("two"))]);
    let line = thread::scope(|s| {
        let how_many = depths.len();
        let deepest = depths.iter().max().copied();
        let sum = depths.iter().sum::<u32>();
        let copy = depths.clone();
        let shown = format!("{:?}", depths);
        let texts: Vec<String> = depths.iter().map(|depth| depth.to_string()).collect();
        let first = names[0].clone();
        let last = names.pop();
        let taken = std::mem::take(&mut names[0]);
        let lengths: Vec<usize> = names.iter().map(|name| name.len()).collect();
        let joined = names.join("-");
        let upper = names[1].to_uppercase();
        let gone = by_name.remove(&1);
        let kept = by_name.get(&2).cloned();
        let size = by_name.get(&2).map(|name| name.len());
        let a = s.spawn(move || format!("{:?}", (how_many, deepest, sum, copy, shown, texts, first, last)));
        let b = s.spawn(move || format!("{:?}", (taken, lengths, joined, upper, gone, kept, size)));
        depths.push(4);
        depths[0] = 9;
        names.push(String::from("yew"));
        names[0].push('!');
        by_name.clear();
        a.join().unwrap() + " " + &b.join().unwrap()
    });
    println!("{}", line);
    println!("{:?} {:?} {}", depths, names, by_name.len());
}

// A reference that the closure of the scope has is not the thing that a
// thread borrows, where the thread goes through it.
fn through_a_reference() {
    let rows = vec![vec![1u32, 2, 3], vec![4, 5]];
    let line = String::from("slack water");
    let mut swell = 0u32;
    let mut count = 0u32;
    let total = thread::scope(|s| {
        let row: &Vec<u32> = &rows[0];
        let word: &str = &line[..5];
        let rising = &mut swell;
        let tally = Tally { from: &rows[1], into: &mut count };
        let a = s.spawn(|| row.len() as u32);
        let b = s.spawn(|| row[1]);
        let c = s.spawn(|| row.iter().sum::<u32>());
        let d = s.spawn(|| word.len() as u32);
        let e = s.spawn(|| word.contains("la") as u32);
        let f = s.spawn(|| row.first().copied().unwrap_or(0) + rows[1][0]);
        s.spawn(|| *rising += 1);
        s.spawn(|| *tally.into = tally.from.iter().sum());
        [a, b, c, d, e, f].into_iter().map(|hand| hand.join().unwrap()).sum::<u32>()
    });
    println!("{} {} {}", total, swell, count);
}

// A scope inside a scope: the threads of the inner one may borrow what the
// closure of the outer one made.
fn one_in_another() {
    let rows = vec![vec![1, 2, 3, 4], vec![5, 6], vec![7]];
    let mut sums = vec![0; rows.len()];
    thread::scope(|outer| {
        let chart = vec![1, 2, 3];
        let mut seen = 0;
        let inner_total = thread::scope(|inner| {
            let a = inner.spawn(|| chart.len());
            inner.spawn(|| seen += 1);
            let b = inner.spawn(|| chart.iter().sum::<i32>() as usize);
            a.join().unwrap() + b.join().unwrap()
        });
        seen += 1;
        let done = outer.spawn(move || {
            drop(chart);
            seen + inner_total
        });
        println!("{}", done.join().unwrap());

        for (row, sum) in rows.iter().zip(sums.iter_mut()) {
            outer.spawn(move || {
                *sum = thread::scope(|inner| {
                    let halves = row.split_at(row.len() / 2);
                    let fore = inner.spawn(move || halves.0.iter().sum::<i32>());
                    let aft = inner.spawn(move || halves.1.iter().sum::<i32>());
                    fore.join().unwrap() + aft.join().unwrap()
                });
            });
        }
        outer.spawn(|| {
            let deeper = outer.spawn(|| rows.len());
            assert_eq!(deeper.join().unwrap(), 3);
        });
    });
    sums.push(-1);
    println!("{:?}", sums);
}

// Functions that are lent the scope, and start threads in it with what they
// were given.
fn doubled<'scope, 'env>(s: &'scope Scope<'scope, 'env>, from: &'env [u32], into: &'env mut Vec<u32>) {
    s.spawn(move || into.extend(from.iter().map(|n| n * 2)));
}

fn measured<'scope>(s: &'scope Scope<'scope, '_>, of: &'scope Vec<u32>) -> ScopedJoinHandle<'scope, usize> {
    s.spawn(|| of.len())
}

fn topped_up<'scope, 'env>(s: &'scope Scope<'scope, 'env>, casks: &'env mut Vec<u32>) {
    s.spawn(|| casks.push(1));
}

fn for_each_of<'scope, 'env, T: Sync, R: Send + 'scope>(
    s: &'scope Scope<'scope, 'env>,
    items: &'scope [T],
    work: &'scope (impl Fn(&T) -> R + Sync),
) -> Vec<ScopedJoinHandle<'scope, R>> {
    let mut hands = Vec::new();
    for item in items {
        hands.push(s.spawn(move || work(item)));
    }
    hands
}

fn lent_the_scope() {
    let from = vec![1u32, 2, 3];
    let mut into = Vec::new();
    let mut casks = Vec::new();
    let words = vec![String::from("tide"), String::from("ebb")];
    let twice = |word: &String| word.len() * 2;
    let n = thread::scope(|s| {
        doubled(s, &from, &mut into);
        topped_up(s, &mut casks);
        let lengths: Vec<usize> = for_each_of(s, &words, &twice).into_iter().map(|hand| hand.join().unwrap()).collect();
        println!("{:?}", lengths);
        measured(s, &from).join().unwrap()
    });
    into.push(0);
    casks.push(2);
    println!("{} {:?} {:?}", n, into, casks);
}

// What lasts for as long as the program does can be lent to any thread.
fn hailed<'a, T: Sync + std::fmt::Debug>(what: &'a T) -> impl FnOnce() -> String + Send + 'a {
    move || format!("{:?}", what)
}

fn lasting() {
    let outside = vec![1u8];
    thread::scope(|s| {
        let limit = &10;
        let two = &(1, 2);
        let none: &[i32] = &[];
        let depth = &FATHOMS[1];
        let wind = WINDS[1];
        let a = s.spawn(move || format!("{}", *limit + two.0 + two.1 + none.len() as i32));
        let b = s.spawn(move || format!("{}", *depth as usize + wind.len()));
        let c = s.spawn(|| format!("{}", FATHOMS[0] + WINDS.len() as u32));
        let more = [
            s.spawn(hailed(&[1, 2, 3])),
            s.spawn(hailed(&7)),
            s.spawn(hailed(&"text")),
            s.spawn(hailed(&WINDS)),
            s.spawn(hailed(&FATHOMS)),
            s.spawn(hailed(&outside)),
        ];
        for hand in [a, b, c].into_iter().chain(more) {
            print!("{} ", hand.join().unwrap());
        }
        println!();
    });
}

// What a thread hands back may borrow what it was lent: and that outlives
// the scope.
fn the_longer<'a>(words: &'a [String]) -> &'a str {
    thread::scope(|s| {
        let half = words.len() / 2;
        let fore = s.spawn(move || words[..half].iter().max_by_key(|word| word.len()));
        let aft = s.spawn(move || words[half..].iter().max_by_key(|word| word.len()));
        let best: Option<&String> = match (fore.join().unwrap(), aft.join().unwrap()) {
            (Some(a), Some(b)) => Some(if a.len() >= b.len() { a } else { b }),
            (a, None) => a,
            (None, b) => b,
        };
        best.map(|word| word.as_str()).unwrap_or("")
    })
}

fn which_row(rows: &[Vec<i32>], wanted: i32) -> Option<usize> {
    thread::scope(|s| {
        let mut hands = Vec::new();
        for (nth, row) in rows.iter().enumerate() {
            if row.is_empty() {
                continue;
            }
            hands.push(s.spawn(move || (nth, row.contains(&wanted))));
        }
        for hand in hands {
            let (nth, there) = hand.join().unwrap();
            if there {
                return Some(nth);
            }
        }
        None
    })
}

fn handed_back() {
    let mut words = vec![String::from("ebb"), String::from("flood"), String::from("neap")];
    let longer = the_longer(&words).to_string();
    words.push(longer);
    println!("{:?}", words);

    let lines = vec![String::from("tide ebb"), String::from("neap spring flood")];
    let mut longest: HashMap<usize, &str> = HashMap::new();
    let mut log = Vec::new();
    let pieces: Vec<&str> = thread::scope(|s| {
        s.spawn(|| log.push(1));
        let mut hands = Vec::new();
        for (nth, line) in lines.iter().enumerate() {
            hands.push((nth, s.spawn(move || line.split(' ').max_by_key(|word| word.len()).unwrap())));
        }
        for (nth, hand) in hands {
            longest.insert(nth, hand.join().unwrap());
        }
        let split = s.spawn(|| lines[0].split(' ').collect::<Vec<&str>>());
        split.join().unwrap()
    });
    log.push(2);
    let mut all: Vec<_> = longest.into_iter().collect();
    all.sort();
    println!("{:?} {:?} {:?}", pieces, all, log);

    let rows = vec![vec![1, 2], vec![], vec![3, 4]];
    println!("{:?} {:?}", which_row(&rows, 4), which_row(&rows, 9));
}

// A method that starts threads over the parts of what it was called on.
impl Hold {
    fn restow(&mut self) -> u32 {
        let checked = &mut self.checked;
        thread::scope(|s| {
            for pair in self.bales.chunks_mut(2) {
                s.spawn(move || pair.iter_mut().for_each(|bale| *bale += 1));
            }
            s.spawn(|| self.casks.push(7));
            *checked += 1;
        });
        self.checked += 1;
        self.checked
    }

    fn weighed(&self) -> u32 {
        thread::scope(|s| {
            let bales = s.spawn(|| self.bales.iter().sum::<u32>());
            let casks = s.spawn(|| self.casks.iter().sum::<u32>());
            bales.join().unwrap() + casks.join().unwrap() + self.checked
        })
    }
}

fn main() {
    each_its_own_part();
    piece_by_piece();
    moved_on();
    made_there_and_given_away();
    worked_out_first();
    through_a_reference();
    one_in_another();
    lent_the_scope();
    lasting();
    handed_back();

    let mut hold = Hold { bales: vec![1, 2, 3], casks: vec![], checked: 0 };
    let checked = hold.restow();
    for round in 0..2 {
        thread::scope(|s| {
            s.spawn(|| hold.bales.push(round));
        });
        hold.casks.push(100 + round);
        thread::scope(|s| {
            let hold = &hold;
            s.spawn(move || assert!(!hold.bales.is_empty()));
            s.spawn(move || assert!(hold.casks.len() > 1));
        });
    }
    println!("{} {} {:?}", checked, hold.weighed(), hold);
}
