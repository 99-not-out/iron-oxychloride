// A range that is written and kept is a value of its own, whatever keeps it:
// a `let` with no type, a tuple, a Vec, an Option, a struct, a closure's
// result, a function that takes any T. Only where it is gone through as soon
// as it is written is it nothing but an iterator.

use std::collections::HashSet;
use std::fmt::Debug;
use std::ops::Range;

fn shown<T: Debug>(value: T) -> String {
    format!("<{:?}>", value)
}

fn added<I: Iterator<Item = i32>>(numbers: I) -> i32 {
    numbers.sum()
}

fn counted<I: IntoIterator>(things: I) -> usize {
    things.into_iter().count()
}

fn leading(things: impl IntoIterator<Item = u8>) -> Vec<u8> {
    things.into_iter().take(2).collect()
}

fn in_a_box() -> Box<dyn Iterator<Item = u32>> {
    Box::new(0..3)
}

fn as_it_comes() -> impl Iterator<Item = u32> {
    4..6
}

fn shelf(upper: bool) -> Range<i32> {
    if upper {
        10..13
    } else {
        5..9
    }
}

fn within<T: PartialOrd + Copy + Debug>(low: T, high: T, x: T) -> bool {
    let span = low..high;
    print!("{:?} ", span);
    span.contains(&x)
}

struct Plot {
    rows: Range<usize>,
    cols: Range<usize>,
}

impl Plot {
    fn area(&self) -> usize {
        self.rows.len() * self.cols.len()
    }
    fn corners(&self) -> Vec<(usize, usize)> {
        let mut found = Vec::new();
        for row in self.rows.clone() {
            for col in self.cols.clone() {
                if (row == self.rows.start || row + 1 == self.rows.end)
                    && (col == self.cols.start || col + 1 == self.cols.end)
                {
                    found.push((row, col));
                }
            }
        }
        found
    }
    fn trim(&mut self) {
        self.rows.next();
        self.cols.next_back();
    }
    fn holds(&self, row: usize, col: usize) -> bool {
        self.rows.contains(&row) && self.cols.contains(&col)
    }
}

fn skip_one(steps: &mut Range<i32>) -> Option<i32> {
    steps.next()
}

fn main() {
    // kept by a `let` that names no type
    let beds = 2..6;
    println!("{:?} {} {}", beds, beds.start, beds.end);
    println!("{} {} {} {}", beds.contains(&3), beds.contains(&6), beds.len(), beds.is_empty());
    let furrows = [10, 11, 12, 13, 14, 15, 16];
    println!("{:?}", &furrows[beds.clone()]);
    for bed in beds.clone() {
        print!("{bed} ");
    }
    println!();
    let twice: Vec<usize> = beds.clone().map(|bed| bed * 2).collect();
    println!("{:?} {:?}", twice, beds);

    let mut walk = 0..3;
    while let Some(step) = walk.next() {
        print!("{step} ");
    }
    println!("{:?}", walk);

    let weeks = 1..=4;
    println!("{:?} {} {} {}", weeks, weeks.start(), weeks.end(), weeks.clone().sum::<i32>());

    // its ends can be changed
    let mut season = 0..10;
    season.start = 4;
    season.end -= 2;
    println!("{:?} {}", season, season.len());
    println!("{:?} {:?}", skip_one(&mut season), season);
    let later = &mut season;
    later.next();
    let next_two: Vec<i32> = later.take(2).collect();
    println!("{:?} {:?}", next_two, season);

    // in a tuple, a Vec, an array, an Option
    let mut both = (0..2, 'a'..='b');
    println!("{:?} {:?}", both.0.next(), both.1.next_back());
    println!("{:?}", both);
    let mut plots = vec![0..3, 10..13];
    plots[0].next();
    plots[1].next_back();
    println!("{:?}", plots);
    for plot in plots.iter_mut() {
        plot.next();
    }
    println!("{:?} {}", plots, plots[1].start);
    let sizes: Vec<usize> = plots.iter().map(|plot| plot.len()).collect();
    let widest = plots.iter().find(|plot| plot.contains(&11));
    println!("{:?} {:?}", sizes, widest);
    let sums: Vec<i32> = plots.into_iter().map(|plot| plot.sum()).collect();
    println!("{:?}", sums);
    let lengths: Vec<usize> = [0..2, 2..5].iter().map(|each| each.len()).collect();
    let run: i32 = vec![0..2, 2..5].into_iter().flatten().sum();
    println!("{:?} {run}", lengths);
    let maybe = Some(3..5);
    if let Some(inner) = maybe {
        println!("{}", inner.end - inner.start);
    }
    println!("{:?}", Some(1..3).map(|each| each.end));
    let mut gathered = Vec::new();
    gathered.push(1..2);
    gathered.push(4..8);
    let taken = gathered.remove(0);
    for x in taken {
        print!("{x} ");
    }
    println!("{:?}", gathered);

    // given to a function that takes any T, or any iterator
    println!("{} {} {}", shown(1..3), shown(1..=3), shown((0..2, vec![0..1, 4..9])));
    println!("{} {} {}", added(0..5), added(0..=5), counted(0..7));
    println!("{:?} {:?}", leading(3..=9), in_a_box().collect::<Vec<_>>());
    println!("{:?}", as_it_comes().collect::<Vec<_>>());
    println!("{:?} {:?}", shelf(true), shelf(false));
    assert_eq!(10..13, shelf(true));
    assert_eq!(shelf(false), 5..9);
    assert!(shelf(true) != (10..14));

    // what a closure gives, and what an `if` does
    let up_to = |n: usize| 0..n;
    println!("{:?} {}", up_to(3), up_to(4).sum::<usize>());
    let chosen = if furrows.len() > 2 { 0..2 } else { 7..9 };
    println!("{:?}", chosen);
    let stepped: Vec<Range<usize>> = (1..3).map(|n| n..n * 2).collect();
    let spread: Vec<usize> = (1..4).flat_map(|n| 0..n).collect();
    println!("{:?} {:?}", stepped, spread);

    // a range of anything that can be compared
    println!("{}", within(1, 5, 3));
    println!("{}", within(1.5, 2.5, 3.0));
    println!("{}", within('a', 'f', 'c'));
    println!("{}", within("ant", "cow", "bee"));
    let words = vec![String::from("apple"), String::from("melon")];
    let between = words[0].clone()..words[1].clone();
    println!("{:?} {}", between, between.contains(&String::from("banana")));
    let Range { start, end } = between;
    println!("{start} {end}");
    let (low, high) = (2, 9);
    let lent = &low..&high;
    println!("{:?} {} {}", lent, lent.contains(&&5), lent.clone() == lent);
    let unit = 0.0..=1.0;
    println!("{:?} {} {}", unit, unit.contains(&1.0), (0.25..0.75).is_empty());

    // a struct of them
    let mut plot = Plot { rows: 0..3, cols: 5..9 };
    println!("{} {:?}", plot.area(), plot.corners());
    plot.trim();
    println!("{} {:?} {} {}", plot.area(), plot.corners(), plot.holds(1, 5), plot.holds(0, 5));
    let Plot { rows, cols } = plot;
    println!("{:?} {:?}", rows, cols);

    // asked where it is written
    println!("{} {} {} {:?}", (3..10).len(), (3..3).is_empty(), (1..4).start, (1..4).clone());
    println!("{} {} {}", (0..5).eq(0..5), (0..5) == (0..5), (1..4).lt(1..5));

    // and still gone through where it is written
    let set: HashSet<i32> = HashSet::from_iter(1..4);
    let mut sorted: Vec<_> = set.into_iter().collect();
    sorted.sort();
    let mut grown = Vec::from_iter(0..3);
    grown.extend(7..9);
    println!("{:?} {:?} {}", sorted, grown, String::from_iter('a'..='e'));
    println!("{:?}", (0..3).zip(5..8).chain((8..10).zip(0..2)).collect::<Vec<_>>());
}
