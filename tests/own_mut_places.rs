// A `&mut` is a reference to the place that was there when it was made: an
// element of a row, a field of what a pointer pointed at. What is done
// afterwards to the index, or to the pointer, does not move it.

struct Buoy {
    depth: i32,
    next: Option<Box<Buoy>>,
}

struct Sounding {
    marks: Vec<i32>,
    at: usize,
}

impl Sounding {
    fn put(&mut self, depth: i32) {
        let slot = &mut self.marks[self.at];
        self.at += 1;
        *slot = depth;
    }
}

fn raise(slot: &mut i32, by: i32) {
    *slot += by;
}

// a slice that a function was lent, and an index that it was given to keep
fn deepen(marks: &mut [i32], mut at: usize) -> i32 {
    let slot = &mut marks[at];
    at += 1;
    *slot += 5;
    marks[at]
}

fn main() {
    // the index is counted on while the reference is still in use
    let mut tide = vec![10, 20, 30];
    let mut hour = 0;
    while hour < 2 {
        let slot = &mut tide[hour];
        hour += 1;
        *slot += hour as i32;
    }
    println!("{:?} {}", tide, hour);

    let mut fixed = [1, 2, 3];
    let mut at = 0;
    let first = &mut fixed[at];
    at = 2;
    *first = 9;
    println!("{:?} {}", fixed, at);
    println!("{} {:?}", deepen(&mut fixed, 0), fixed);

    // a row of rows, and each index on its own
    let mut chart = vec![vec![0; 3]; 2];
    let mut column = 0;
    for row in 0..2 {
        let cell = &mut chart[row][column];
        column += 1;
        *cell = 7;
    }
    println!("{:?} {}", chart, column);

    // the variable of a `for` goes on, and what was lent stays where it was
    let mut berths = [1, 2, 3, 4];
    let mut last = &mut berths[0];
    for n in 0..3 {
        last = &mut berths[n];
    }
    *last = 9;
    println!("{:?}", berths);

    // an argument is worked out before the ones after it
    let mut log = vec![0; 3];
    let mut entry = 0;
    raise(&mut log[entry], {
        entry += 1;
        entry as i32
    });
    println!("{:?} {}", log, entry);

    // a closure that took the reference has what the reference was
    let mut tally = vec![0; 3];
    let mut which = 0;
    {
        let slot = &mut tally[which];
        which += 1;
        let mut add = |n: i32| *slot += n;
        add(1);
        add(2);
    }
    println!("{:?} {}", tally, which);

    // two halves, and one index for both
    let mut pairs = vec![1, 2, 3, 4];
    let (left, right) = pairs.split_at_mut(2);
    let mut k = 0;
    let a = &mut left[k];
    let b = &mut right[k];
    k += 1;
    std::mem::swap(a, b);
    println!("{:?} {}", pairs, k);

    // an index that is a field, counted on by the method that lends the element
    let mut sounding = Sounding { marks: vec![0; 3], at: 0 };
    sounding.put(5);
    sounding.put(6);
    println!("{:?} {}", sounding.marks, sounding.at);

    // a pointer that is given something else to point at
    let mut near = Buoy { depth: 1, next: None };
    let mut far = Buoy { depth: 2, next: None };
    let mut watched = &mut near;
    let depth = &mut watched.depth;
    watched = &mut far;
    watched.depth = 5;
    *depth = 9;
    println!("{} {}", near.depth, far.depth);

    // and one that is walked along a chain
    let mut chain = Buoy { depth: 1, next: Some(Box::new(Buoy { depth: 2, next: None })) };
    {
        let mut here = &mut chain;
        let first = &mut here.depth;
        here = here.next.as_mut().unwrap();
        here.depth += 10;
        *first += 100;
    }
    println!("{} {}", chain.depth, chain.next.as_ref().unwrap().depth);

    // the element of a tuple, and of a row that a variable refers to
    let mut port = (1, 2);
    let mut starboard = (3, 4);
    let mut side = &mut port;
    let second = &mut side.1;
    side = &mut starboard;
    side.1 = 9;
    *second = 7;
    println!("{:?} {:?}", port, starboard);

    let mut decks = vec![vec![0; 3]; 2];
    let mut spare = vec![0; 3];
    let mut deck = &mut decks[0];
    let plank = &mut deck[1];
    deck = &mut spare;
    deck[1] = 5;
    *plank = 7;
    println!("{:?} {:?}", decks, spare);

    // what a pattern lends is lent of what was matched
    let mut flood = Some(1);
    let mut ebb = Some(2);
    let mut turn = &mut flood;
    if let Some(height) = turn {
        turn = &mut ebb;
        *height = 7;
        if let Some(other) = turn {
            *other = 8;
        }
    }
    println!("{:?} {:?}", flood, ebb);

    let mut spring = (1, 2);
    let mut neap = (3, 4);
    let mut range = &mut spring;
    match range {
        (low, _) => {
            range = &mut neap;
            range.0 = 30;
            *low = 10;
        }
    }
    println!("{:?} {:?}", spring, neap);

    let mut readings = vec![Some(1), None, Some(3)];
    let mut n = 0;
    while n < readings.len() {
        if let Some(reading) = &mut readings[n] {
            n += 1;
            *reading *= 10;
        } else {
            n += 1;
        }
    }
    println!("{:?} {}", readings, n);
}
