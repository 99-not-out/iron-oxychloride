// A clone of an iterator is another iterator: it has what the first had
// left, and neither takes anything from the other.
use std::iter::Peekable;
use std::str::Chars;

/// Every pair of marks, which goes through the second of the two again for
/// each one of the first.
fn pairs<A, B>(across: A, down: B) -> Vec<(char, u8)>
where
    A: Iterator<Item = char>,
    B: Iterator<Item = u8> + Clone,
{
    let mut found = Vec::new();
    for column in across {
        for row in down.clone() {
            found.push((column, row));
        }
    }
    found
}

fn rounds<I: Iterator<Item = char> + Clone>(marks: I) -> usize {
    let mut seen = 0;
    for _ in 0..3 {
        seen += marks.clone().count();
    }
    seen + marks.count()
}

/// A reader of a signal, which can be copied where it stands.
#[derive(Clone)]
struct Signal<'a> {
    left: Peekable<Chars<'a>>,
    read: usize,
}

impl<'a> Signal<'a> {
    fn word(&mut self) -> String {
        let mut word = String::new();
        while let Some(&mark) = self.left.peek() {
            self.left.next();
            self.read += 1;
            if mark == ' ' {
                break;
            }
            word.push(mark);
        }
        word
    }
}

#[derive(Clone)]
struct Lamps {
    lit: u32,
}

impl Iterator for Lamps {
    type Item = u32;

    fn next(&mut self) -> Option<u32> {
        if self.lit == 0 {
            None
        } else {
            self.lit -= 1;
            Some(self.lit)
        }
    }
}

fn twice_over<I: Iterator<Item = u32> + Clone>(lamps: I) -> (u32, Vec<u32>) {
    (lamps.clone().sum(), lamps.collect())
}

fn main() {
    // one after the other, and the first is whole
    let letters = "abcd".chars();
    let again = letters.clone();
    println!("{} {}", letters.count(), again.count());
    println!("{}", rounds("xyz".chars()));
    println!("{:?}", pairs("pq".chars(), [7, 8, 9].into_iter()));

    // a clone starts where the first had come to
    let mut walk = [1, 2, 3, 4, 5].iter();
    walk.next();
    let rest = walk.clone();
    walk.next();
    println!("{:?} {:?}", walk.collect::<Vec<_>>(), rest.collect::<Vec<_>>());

    // the two are taken from in turn, from either end
    let mut fore = (10..16).map(|n| n * 2);
    let mut aft = fore.clone();
    println!("{:?} {:?} {:?}", fore.next(), aft.next_back(), aft.next());
    println!("{:?} {:?} {:?}", fore.next_back(), fore.next_back(), aft.next());
    println!("{} {}", fore.len(), aft.len());
    println!("{:?} {:?}", fore.collect::<Vec<_>>(), aft.rev().collect::<Vec<_>>());

    // a clone of a clone, and what each is made into
    let marks = "hoist the colours".split(' ').filter(|word| word.len() > 3).enumerate();
    let second = marks.clone();
    let third = second.clone().skip(1);
    println!("{:?}", second.zip(third).collect::<Vec<_>>());
    println!("{:?}", marks.last());

    // looking ahead from where a loop has come to
    let mut signal = "ab-cd-e".chars();
    while let Some(mark) = signal.next() {
        if mark == '-' {
            let ahead: String = signal.clone().take(2).collect();
            print!("[{ahead}] ");
        }
    }
    println!();

    // one that does not end
    let count = 1u64..;
    let odd = count.clone().step_by(2);
    println!("{:?} {:?}", count.take(3).collect::<Vec<_>>(), odd.take(3).collect::<Vec<_>>());
    let beat = ["dot", "dash"].into_iter().cycle();
    let offbeat = beat.clone().skip(1);
    println!("{:?}", beat.zip(offbeat).take(3).collect::<Vec<_>>());

    // what was looked at and not taken is the clone's next as well
    let mut depths = [4, 9, 2].into_iter().peekable();
    println!("{:?}", depths.peek());
    let mut copy = depths.clone();
    println!("{:?} {:?} {:?}", depths.next(), copy.peek().copied(), copy.next());
    println!("{:?} {:?}", depths.collect::<Vec<_>>(), copy.collect::<Vec<_>>());

    // items that are owned: each has its own
    let names = vec![String::from("fore"), String::from("main")].into_iter();
    let others = names.clone();
    let masts: Vec<String> = names
        .map(|mut name| {
            name.push_str("mast");
            name
        })
        .collect();
    println!("{:?} {:?}", masts, others.collect::<Vec<_>>());

    // inside a struct, a tuple and an Option
    let mut signal = Signal { left: "heave to now".chars().peekable(), read: 0 };
    println!("{}", signal.word());
    let mut kept = signal.clone();
    println!("{} {} {}", signal.word(), signal.word(), signal.read);
    println!("{} {}", kept.word(), kept.read);
    let pair = ("xy".chars(), Some([1.5, 2.5].iter()));
    let mut other = pair.clone();
    other.0.next();
    println!("{:?} {:?}", pair.0.collect::<String>(), other.0.collect::<String>());
    println!("{:?} {:?}", pair.1.map(|it| it.count()), other.1.map(|it| it.sum::<f64>()));

    // an iterator of the program's
    println!("{:?}", twice_over(Lamps { lit: 4 }));
    let lamps = Lamps { lit: 3 }.map(|lamp| lamp + 1);
    println!("{:?} {:?}", lamps.clone().max(), lamps.min());
}
