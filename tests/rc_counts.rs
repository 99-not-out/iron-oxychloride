// Rc: one value with several owners, and a count of them that goes up with
// each clone and down as each owner goes out of scope.

use std::rc::Rc;

#[derive(Debug, PartialEq)]
struct Chart {
    name: String,
    soundings: Vec<u32>,
}

impl Chart {
    fn deepest(&self) -> u32 {
        self.soundings.iter().copied().max().unwrap_or(0)
    }
}

#[derive(Clone, Copy)]
struct Fix {
    north: i32,
    east: i32,
}

impl Fix {
    fn turned(self) -> Fix {
        Fix { north: self.east, east: self.north }
    }
}

struct Boat {
    name: &'static str,
    chart: Rc<Chart>,
}

fn holders(chart: &Rc<Chart>) -> usize {
    Rc::strong_count(chart)
}

// takes a share, and gives it up on the way out
fn glance(chart: Rc<Chart>) -> usize {
    Rc::strong_count(&chart)
}

// takes a share and hands the same one back
fn pass(chart: Rc<Chart>) -> Rc<Chart> {
    chart
}

fn fit_out(name: &'static str, chart: &Rc<Chart>) -> Boat {
    Boat { name, chart: Rc::clone(chart) }
}

fn main() {
    let chart = Rc::new(Chart { name: String::from("Outer Bar"), soundings: vec![4, 11, 7] });
    println!("{}", Rc::strong_count(&chart));

    // what is inside is reached through it
    println!("{} {} {}", chart.name, chart.soundings.len(), chart.deepest());
    println!("{:?}", chart);

    let second = Rc::clone(&chart);
    let third = chart.clone();
    println!("{} {} {}", Rc::strong_count(&chart), Rc::strong_count(&second), holders(&third));
    println!("{} {}", Rc::ptr_eq(&chart, &second), second == third);
    {
        let fourth = Rc::clone(&third);
        println!("{} {}", holders(&chart), fourth.name);
    }
    println!("{}", holders(&chart));
    drop(second);
    println!("{}", holders(&chart));

    // moved: the same share under another name
    let moved = third;
    println!("{}", holders(&moved));
    println!("{}", glance(Rc::clone(&chart)));
    println!("{}", holders(&chart));
    println!("{}", glance(moved));
    println!("{}", holders(&chart));
    let back = pass(Rc::clone(&chart));
    println!("{} {}", holders(&chart), holders(&back));

    // held by structs, in a Vec
    let mut fleet: Vec<Boat> = Vec::new();
    for name in ["Curlew", "Petrel", "Gannet", "Shag"] {
        fleet.push(fit_out(name, &chart));
    }
    println!("{} {}", holders(&chart), fleet[1].chart.deepest());
    let last = fleet.pop();
    println!("{} {:?}", holders(&chart), last.as_ref().map(|boat| boat.name));
    drop(last);
    println!("{}", holders(&chart));
    fleet.pop();
    println!("{}", holders(&chart));
    fleet.truncate(1);
    println!("{} {}", holders(&chart), fleet[0].name);
    fleet.clear();
    println!("{} {}", holders(&chart), fleet.len());

    // one that is replaced gives up its share
    let other = Rc::new(Chart { name: String::from("Spit"), soundings: Vec::new() });
    let mut current = Rc::clone(&chart);
    println!("{} {} {}", holders(&chart), holders(&other), current.name);
    current = Rc::clone(&other);
    println!("{} {} {}", holders(&chart), holders(&other), current.name);
    current = pass(current);
    println!("{} {}", holders(&other), current.deepest());

    // in an Option
    let mut spare: Option<Rc<Chart>> = Some(Rc::clone(&chart));
    println!("{}", holders(&chart));
    spare = None;
    println!("{} {}", holders(&chart), spare.is_none());
    spare = Some(Rc::clone(&chart));
    let taken = spare.take();
    println!("{} {}", holders(&chart), spare.is_none());
    if let Some(held) = taken {
        println!("{} {}", holders(&held), held.name);
    }
    println!("{}", holders(&chart));

    // a share nobody keeps lasts as long as the statement that made it
    println!("{}", Rc::strong_count(&Rc::clone(&chart)));
    println!("{}", holders(&chart));
    Rc::clone(&chart);
    let _ = Rc::clone(&chart);
    println!("{}", holders(&chart));
    let _kept = Rc::clone(&chart);
    println!("{}", holders(&chart));

    // a name used again hides the old share, and does not give it up
    let back = Rc::clone(&back);
    let back = Rc::clone(&back);
    println!("{} {}", holders(&chart), back.name);

    // every turn of a loop gives up what it took
    let mut most = 0;
    for _ in 0..3 {
        let share = Rc::clone(&chart);
        let again = Rc::clone(&share);
        most = most.max(holders(&again));
    }
    println!("{} {}", most, holders(&chart));
    let mut shares = vec![Rc::clone(&chart), Rc::clone(&chart)];
    while let Some(share) = shares.pop() {
        if shares.is_empty() {
            println!("{} {}", holders(&share), shares.len());
        }
    }
    println!("{}", holders(&chart));

    // shares handed over one by one
    let pile = vec![Rc::clone(&chart), Rc::clone(&other), Rc::clone(&chart)];
    println!("{} {}", holders(&chart), holders(&other));
    for share in pile {
        if share.name == "Spit" {
            println!("{} {}", holders(&chart), holders(&share));
        }
    }
    println!("{} {}", holders(&chart), holders(&other));
    // a method of what it points to that takes that by value is given a copy, and the pointer stays
    let depth = Rc::new(12u32);
    let fix = Rc::new(Fix { north: 51, east: -3 });
    println!("{} {}", depth.pow(2), fix.turned().east);
    let also = Rc::clone(&fix);
    println!("{} {} {} {}", depth, fix.north, also.turned().turned().north, Rc::strong_count(&fix));
}
