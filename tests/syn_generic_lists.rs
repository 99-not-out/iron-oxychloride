// The types that a path is given, between `<` and `>`, are read one way
// wherever they stand: after the name of a type, after a function's or a
// method's with `::`, in a pattern, in what a macro matched. A comma may
// follow the last of them, as rustfmt writes one when it breaks the list
// over lines; there may be none at all; and where the first of them begins
// with a `<` of its own the two stand together, `<<`, and are no shift.

use std::collections::HashMap;

// as rustfmt breaks a long list
type Ledger = HashMap<
    String,
    Vec<u16>,
>;

type Reading<
    T,
    E = String,
> = Result<T, E>;

trait Gauge {
    type Unit;
    fn read(&self) -> Self::Unit;
}

struct RainGauge(u16);
struct WindVane;

impl Gauge for RainGauge {
    type Unit = u16;
    fn read(&self) -> u16 {
        self.0
    }
}

impl Gauge for WindVane {
    type Unit = char;
    fn read(&self) -> char {
        'N'
    }
}

struct Blank;

impl Blank {
    fn of<T: Default>(&self) -> T {
        T::default()
    }
}

trait Mint {
    fn mint<T: Default>() -> T;
}

struct Office;

impl Mint for Office {
    fn mint<T: Default>() -> T {
        T::default()
    }
}

struct Label<'a> {
    text: &'a str,
}

// `<<`: the first type of the list is itself written with a `<`
fn twice<G: Gauge>(gauge: &G) -> Vec<<G as Gauge>::Unit> {
    vec![gauge.read(), gauge.read()]
}

fn first_of<I: Iterator>(mut items: I) -> Option<<I as Iterator>::Item> {
    items.next()
}

fn at_rest<G: Gauge>(_gauge: &G) -> G::Unit
where
    G::Unit: Default,
{
    <<G as Gauge>::Unit as Default>::default()
}

fn unread<G: Gauge>(_gauge: &G) -> G::Unit
where
    G::Unit: Default,
{
    Blank.of::<<G as Gauge>::Unit>()
}

fn no_readings<G: Gauge>(_gauge: &G) -> Vec<G::Unit> {
    Vec::<<G as Gauge>::Unit>::new()
}

fn one_reading<G: Gauge>(gauge: &G) -> Option<<G as Gauge>::Unit> {
    Option::<<G as Gauge>::Unit>::Some(gauge.read())
}

// a comma after the last type, where the list closes another list as well
fn by_day(readings: &[u16]) -> Vec<Vec<u16,>> {
    readings.chunks(2).map(|day| day.to_vec()).collect::<Vec<Vec<u16,>,>>()
}

fn checked(raw: u16) -> Reading<u16,> {
    if raw < 500 {
        Ok(raw)
    } else {
        Err(format!("{raw} is off the scale"))
    }
}

fn both() -> Result<
    (u16, char),
    Box<dyn std::error::Error>,
> {
    Ok((RainGauge(3).read(), WindVane.read()))
}

fn longest<T: PartialOrd + Copy,>(items: &[T],) -> T {
    let mut most = items[0];
    for &item in items {
        if item > most {
            most = item;
        }
    }
    most
}

// What a macro matched as a path or as a type is read as a type again.
macro_rules! none_yet {
    ($p:path) => {{
        let made: $p = Default::default();
        made
    }};
}

macro_rules! nothing_of {
    ($t:ty) => {
        <$t as Default>::default()
    };
}

// What one rule of a macro read as a type, and then did not take, is as it
// was written for the next rule: there `<<` is a shift again.
macro_rules! told {
    ($t:ty, $n:expr) => {
        "a type and a number"
    };
    ($name:ident << $($rest:tt)*) => {
        concat!("the name `", stringify!($name), "` and a shift")
    };
}

// A macro may write a list with nothing in it.
trait Station {
    fn name(&self) -> String;
}

macro_rules! station {
    ($name:ident <$($param:ident),*> $said:expr) => {
        impl<$($param),*> Station for $name<$($param),*> {
            fn name(&self) -> String {
                String::from($said)
            }
        }
    };
}

struct Hut;
struct Mast<T>(T);

station!(Hut<> "the hut");
station!(Mast<T> "the mast");

fn main() {
    let mut ledger: Ledger = HashMap::new();
    ledger.insert("rain".to_string(), vec![3, 0, 12]);
    println!("{:?}", ledger);

    let dry: Vec<u16,> = Vec::new();
    let wet = Vec::<u16,>::with_capacity(4);
    println!("{} {}", dry.len(), wet.len());
    println!("{}", "41".parse::<u16,>().unwrap() + 1);
    println!("{:?}", (1..4).collect::<Vec<u16>,>());
    println!("{}", <Office as Mint>::mint::<u16,>());
    match Some(7u16) {
        Option::<u16,>::Some(reading) => println!("read {}", reading),
        None => println!("no reading"),
    }
    let label: Label<'static,> = Label { text: "dew point" };
    println!("{}", label.text);
    println!("{:?}", by_day(&[1, 2, 3, 4, 5]));
    println!("{:?} {:?}", checked(120), checked(900));
    println!("{:?}", both().unwrap());
    println!("{} {}", longest(&[3, 9, 4]), longest(&['r', 'a', 'i', 'n']));

    println!("{:?} {:?}", twice(&RainGauge(8)), twice(&WindVane));
    println!("{:?}", first_of([4, 5].into_iter()));
    println!("{} {:?}", at_rest(&RainGauge(8)), at_rest(&WindVane));
    println!("{} {:?}", unread(&RainGauge(8)), unread(&WindVane));
    println!("{:?} {:?}", no_readings(&RainGauge(8)), one_reading(&WindVane));

    let gusts: Vec<u8> = none_yet!(Vec<u8,>);
    let calm = nothing_of!(Option<Vec<u8,>,>);
    println!("{:?} {:?}", gusts, calm);

    println!("{}", told!(Vec<<RainGauge as Gauge>::Unit>, 3));
    println!("{}", told!(Vec<<RainGauge as Gauge>::Unit> | 3));

    // none at all
    let quiet = Vec::<>::new();
    let heard: Vec<u8> = [1u8, 2].iter().copied().collect::<>();
    let hut: Hut<> = Hut;
    println!("{:?} {:?} {}", quiet as Vec<char>, heard, hut.name());
    println!("{} and {}", Hut.name(), Mast(0u8).name());
}
