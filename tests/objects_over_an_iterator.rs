//! Trait objects of traits that have `Iterator`, or one of those over it,
//! above them. What such a trait has of its own is called on the object.

/// A queue at a counter, called in turn.
trait Queue: Iterator<Item = u32> {
    fn counter(&self) -> String;
    fn close(&mut self);
}

/// A shelf that is emptied from either end.
trait Shelf: DoubleEndedIterator<Item = &'static str> {
    fn label(&self) -> &str;
}

/// A roll of tickets, which knows how many are left.
trait Roll: ExactSizeIterator<Item = u32> {
    fn colour(&self) -> char;
    fn torn(&self) -> u32 {
        0
    }
}

struct Tickets {
    next: u32,
    last: u32,
}

impl Iterator for Tickets {
    type Item = u32;

    fn next(&mut self) -> Option<u32> {
        if self.next > self.last {
            return None;
        }
        self.next += 1;
        Some(self.next - 1)
    }

    fn size_hint(&self) -> (usize, Option<usize>) {
        let left = (self.last + 1 - self.next) as usize;
        (left, Some(left))
    }
}

impl ExactSizeIterator for Tickets {}

impl Queue for Tickets {
    fn counter(&self) -> String {
        format!("{} to {}", self.next, self.last)
    }

    fn close(&mut self) {
        self.last = self.next - 1;
    }
}

impl Roll for Tickets {
    fn colour(&self) -> char {
        if self.last > 50 {
            'r'
        } else {
            'b'
        }
    }
}

struct Jars(Vec<&'static str>);

impl Iterator for Jars {
    type Item = &'static str;

    fn next(&mut self) -> Option<&'static str> {
        if self.0.is_empty() {
            None
        } else {
            Some(self.0.remove(0))
        }
    }
}

impl DoubleEndedIterator for Jars {
    fn next_back(&mut self) -> Option<&'static str> {
        self.0.pop()
    }
}

impl Shelf for Jars {
    fn label(&self) -> &str {
        self.0.first().copied().unwrap_or("bare")
    }
}

fn describe(queue: &dyn Queue) -> String {
    format!("counter {}", queue.counter())
}

fn shut(queue: &mut dyn Queue) {
    queue.close();
}

fn main() {
    let mut tickets = Tickets { next: 41, last: 44 };
    println!("{}", describe(&tickets));
    println!("{:?} {:?}", tickets.next(), tickets.next());
    println!("{}", describe(&tickets));
    shut(&mut tickets);
    println!("{} {:?}", describe(&tickets), tickets.next());

    let shelves: Vec<Box<dyn Shelf>> = vec![
        Box::new(Jars(vec!["quince", "damson"])),
        Box::new(Jars(Vec::new())),
    ];
    for shelf in &shelves {
        println!("{}", shelf.label());
    }

    let rolls: [&dyn Roll; 2] = [
        &Tickets { next: 1, last: 9 },
        &Tickets { next: 1, last: 90 },
    ];
    for roll in rolls {
        println!("{} {}", roll.colour(), roll.torn());
    }
}
