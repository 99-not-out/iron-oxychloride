// What the braces ask for reaches a value whatever way the value is come
// by: a number behind a `dyn Display` is padded with noughts and given its
// sign as one whose type is written, a `bool` or a `char` is cut to a
// precision, and what an `impl Debug` of several lines writes is set in
// under whatever `{:#?}` is laying out around it.

use std::fmt::{self, Debug, Display};

// one line when asked plainly, several when asked with `#`
struct Parcel {
    to: &'static str,
    grams: u32,
}

impl Debug for Parcel {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        if f.alternate() {
            write!(f, "Parcel\n  to: {}\n  grams: {}\nend", self.to, self.grams)
        } else {
            write!(f, "Parcel({}, {}g)", self.to, self.grams)
        }
    }
}

// always several lines, the last of them empty
struct Stamp(u8);

impl Debug for Stamp {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        writeln!(f, "stamp")?;
        writeln!(f, "{}p", self.0)
    }
}

#[derive(Debug)]
struct Van {
    plate: &'static str,
    load: Vec<Parcel>,
    held: Option<Parcel>,
    franked: (Stamp, u8),
}

#[derive(Debug)]
enum Stop {
    Depot,
    Drop(Parcel),
    Swap { out: Parcel, back: Parcel },
}

fn shown<T: Display>(x: T) -> String {
    format!("[{}] [{:.1}] [{:.0}] [{:>7}] [{:<7.2}] [{:^7}] [{:+}] [{:07}] [{:+07.1}]", x, x, x, x, x, x, x, x, x)
}

fn row(label: &str, cells: &[&dyn Display]) {
    print!("{:<6}", label);
    for cell in cells {
        print!("|{:+08.2}", cell);
    }
    println!("|");
}

fn main() {
    // a precision cuts `true`, `false` and a char short, with a width or without
    println!("[{:.1}] [{:.0}] [{:.3}] [{:.9}] [{:6.1}] [{:>6.2}]", true, false, true, false, true, false);
    println!("[{:.0}] [{:.1}] [{:3.0}] [{:<3.1}]", 'x', 'y', 'z', 'w');
    let yes = true;
    let letter = 'k';
    println!("[{yes:.2}] [{letter:.0}] [{:.*}] [{:.*}]", 1, yes, 0, letter);

    // the same where the type is a parameter
    println!("{}", shown(true));
    println!("{}", shown('q'));
    println!("{}", shown(7));
    println!("{}", shown(-7i8));
    println!("{}", shown(2.5));
    println!("{}", shown(-0.125f32));
    println!("{}", shown("word"));
    println!("{}", shown(String::from("longer text")));

    // behind a `&dyn Display`
    let whole: &dyn Display = &42;
    println!("[{:05}] [{:+}] [{:<5}] [{:^5}] [{:>5}] [{:+05}] [{:*>5}] [{:.1}]", whole, whole, whole, whole, whole, whole, whole, whole);
    let owed: &dyn Display = &-42i64;
    println!("[{:05}] [{:+}] [{:<5}] [{:^5}] [{:>5}] [{:+05}] [{:*>5}] [{:#}]", owed, owed, owed, owed, owed, owed, owed, owed);
    let part: &dyn Display = &1.5f32;
    println!("[{:05}] [{:+}] [{:<5}] [{:^5}] [{:+05}] [{:*>5}] [{:.2}] [{:+.0}] [{:07.3}]", part, part, part, part, part, part, part, part, part);
    let wide = 6;
    println!("[{:0wide$}] [{:+0w$.p$}]", whole, part, w = wide + 2, p = 2);

    // in a Box, and in a Vec of them
    let debt: Box<dyn Display> = Box::new(-0.25);
    println!("[{:07}] [{:+}] [{:<7}] [{:+07.1}] [{:e}]", debt, debt, debt, debt, -0.25);
    let word: Box<dyn Display> = Box::new("text");
    println!("[{:07}] [{:+}] [{:<7}] [{:>7.2}] [{:.1}]", word, word, word, word, word);
    let mark: Box<dyn Display> = Box::new('c');
    println!("[{:03}] [{:+}] [{:<3}] [{:>3}] [{:.0}]", mark, mark, mark, mark, mark);
    let flag: Box<dyn Display> = Box::new(true);
    println!("[{:07}] [{:+}] [{:<7}] [{:>7.2}] [{:.1}]", flag, flag, flag, flag, flag);
    let mixed: Vec<Box<dyn Display>> = vec![Box::new(1), Box::new(2.5), Box::new("s"), Box::new('c'), Box::new(false), Box::new(u64::MAX)];
    for item in &mixed {
        print!("[{:+06.1}]", item);
    }
    println!();
    for item in mixed.iter() {
        print!("[{:>4}]", item);
    }
    println!();
    row("first", &[&3, &-4.5, &"ab", &'c', &true]);
    row("next", &[&0, &0.0, &-0.0, &1234567, &f64::INFINITY]);

    // `{:#?}` of several lines, by itself and inside other things
    let parcel = Parcel { to: "Ostend", grams: 250 };
    println!("{:?}", parcel);
    println!("{:#?}", parcel);
    println!("{:#?}", vec![Parcel { to: "Bruges", grams: 80 }, Parcel { to: "Ghent", grams: 1200 }]);
    println!("{:#?}", (Parcel { to: "Liege", grams: 5 }, 5));
    println!("{:#?}", Some(Some(Parcel { to: "Namur", grams: 61 })));
    let van = Van {
        plate: "1-ABC-234",
        load: vec![Parcel { to: "Mons", grams: 900 }, Parcel { to: "Ypres", grams: 45 }],
        held: Some(Parcel { to: "Spa", grams: 3 }),
        franked: (Stamp(40), 2),
    };
    println!("{:?}", van);
    println!("{:#?}", van);
    println!("{:#?}", [Stop::Depot, Stop::Drop(Parcel { to: "Arlon", grams: 7 })]);
    let swap = Stop::Swap { out: Parcel { to: "Hasselt", grams: 10 }, back: Parcel { to: "Genk", grams: 11 } };
    println!("{:#?}", swap);
    println!("{:#?}", Ok::<Stamp, ()>(Stamp(9)));
    let boxed: Box<dyn Debug> = Box::new(vec![Parcel { to: "Aalst", grams: 1 }]);
    println!("{:#?}", boxed);
}
