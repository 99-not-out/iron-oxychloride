// A width or a precision on {:?} is for the numbers inside, however deep they are:
// the brackets, names and quoted text around them are printed as they are.
use std::collections::HashMap;
use std::fmt;
use std::fmt::Write;
use std::rc::Rc;
use std::time::Duration;

#[derive(Debug, Clone, PartialEq)]
struct Sounding {
    place: &'static str,
    depth: f64,
    casts: u8,
    firm: bool,
}

#[derive(Debug)]
enum Mark {
    Unlit,
    Buoy(f64),
    Beacon { height: f32, flashes: u32 },
}

#[derive(Debug)]
struct Fathoms(i32);

#[derive(Debug)]
struct Leg {
    took: Duration,
    marks: Vec<Mark>,
    note: Option<String>,
}

// one that prints itself: what the braces asked for is there to be read
struct Bearing(u16);

impl fmt::Debug for Bearing {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        match f.width() {
            Some(width) => write!(f, "{:0width$}T", self.0, width = width),
            None => write!(f, "{}T", self.0),
        }
    }
}

// and one that rounds the first of its two numbers, if it is asked to
struct Pair(f64, f64);

impl fmt::Debug for Pair {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        match f.precision() {
            Some(places) => write!(f, "<{:.*} | {:?}>", places, self.0, self.1),
            None => write!(f, "<{:?} | {:?}>", self.0, self.1),
        }
    }
}

fn main() {
    // precision rounds each number
    let depths = vec![1.0, 2.5, 3.14159];
    println!("{:.2?}", depths);
    println!("{:.1?} {:.0?} {:.3?}", (0.25f64, 1.75f32), Some(2.5), [[0.5f32; 2]; 2]);
    println!("{:.1?}", Sounding { place: "bar", depth: 20.25, casts: 3, firm: true });
    println!("{:.1?} {:.1?} {:.1?}", Mark::Unlit, Mark::Buoy(1.25), Mark::Beacon { height: 2.26, flashes: 4 });
    println!("{:.2?} {:.1?}", "left as it is", 'q');

    // width pads each number, and each `true`, `false` and `()`
    println!("{:5?}|{:<5?}|{:^5?}|{:>5?}", 7, 7, 7, 7);
    println!("{:5?}|{:<5?}|{:>5?}|{:5?}", "ab", 'c', true, ());
    println!("{:4?}", [1, 22, 333]);
    println!("{:>6.2?}", [0.5, 10.0]);
    println!("{:03?} {:+?} {:+.1?} {:*^5?}", vec![1, -2], [1, -2], (1.0, -2.0), (8, 9u8));
    println!("{:6?}", Sounding { place: "spit", depth: 0.5, casts: 3, firm: false });
    println!("{:5?}|{:5?}|{:3?}", Mark::Unlit, Fathoms(3), Fathoms(-12));
    println!("{:8?}|{:8?}|{:8?}|{:8?}", Some(1), None::<i32>, Ok::<i32, String>(2), Err::<i32, &str>("no"));
    println!("{:10?}|{:10?}|", String::from("own"), vec!["a"]);

    // through a Box, an Rc and a reference; in a map; in a struct of structs
    println!("{:5.1?} {:5?} {:5?}", Box::new(2.25), Rc::new(4), &&6);
    let mut tides: HashMap<u8, f64> = HashMap::new();
    tides.insert(6, 3.875);
    println!("{:6.2?}", tides);
    let leg = Leg {
        took: Duration::from_millis(92_750),
        marks: vec![Mark::Buoy(0.125), Mark::Unlit, Mark::Beacon { height: 11.5, flashes: 2 }],
        note: Some(String::from("fog")),
    };
    println!("{:?}", leg);
    println!("{:.1?}", leg);
    println!("{:7.2?}", (leg.took, Some(Duration::from_micros(1_500)), [Duration::ZERO]));

    // {:#?} lays it out, and the numbers are still padded and rounded
    println!("{:#.1?}", vec![(1.25, "a")]);
    println!("{:#5?}", Some(3));
    println!("{:#6.2?}", Sounding { place: "bar", depth: 20.255, casts: 12, firm: true });

    // an impl of one's own sees the width, and decides
    println!("{:?} {:5?} {:?}", Bearing(45), Bearing(45), [Bearing(7), Bearing(310)]);
    println!("{:4?} {:#4?}", [Bearing(7)], Some(Bearing(90)));
    println!("{:?} {:.1?} {:6.2?}", Pair(1.25, 1.25), Pair(1.25, 1.25), [Pair(0.5, 0.5)]);

    // and the same in the other macros
    let line = format!("{:>4?}|{:.2?}", [5], (1.005, 2));
    assert_eq!(line, "[   5]|(1.00, 2)");
    eprintln!("{:3?}", [0]);
    let mut out = String::new();
    write!(out, "{:2?}", (1, "x")).unwrap();
    println!("{} {}", line, out);
}
