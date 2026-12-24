// What a boxed trait object owns goes when the box does, whatever kind of value is in the box.

use std::fmt;
use std::rc::Rc;

#[derive(Debug)]
struct Keg(&'static str);

impl fmt::Display for Keg {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        write!(f, "a keg of {}", self.0)
    }
}

impl Drop for Keg {
    fn drop(&mut self) {
        println!("  keg of {} is staved in", self.0);
    }
}

trait Stowed {
    fn gallons(&self) -> u32;
}

impl Stowed for Keg {
    fn gallons(&self) -> u32 {
        self.0.len() as u32
    }
}

impl Stowed for Vec<Keg> {
    fn gallons(&self) -> u32 {
        self.iter().map(|keg| keg.gallons()).sum()
    }
}

impl Stowed for (Keg, u32) {
    fn gallons(&self) -> u32 {
        self.0.gallons() * self.1
    }
}

impl Stowed for Option<Keg> {
    fn gallons(&self) -> u32 {
        match self {
            Some(keg) => keg.gallons(),
            None => 0,
        }
    }
}

impl Stowed for Rc<String> {
    fn gallons(&self) -> u32 {
        Rc::strong_count(self) as u32
    }
}

enum Rack {
    Bare,
    Pair(Keg, Keg),
    Tagged(Rc<String>),
}

impl Stowed for Rack {
    fn gallons(&self) -> u32 {
        match self {
            Rack::Bare => 0,
            Rack::Pair(a, b) => a.gallons() + b.gallons(),
            Rack::Tagged(tag) => tag.len() as u32,
        }
    }
}

impl<'a> Stowed for (&'a Keg, Keg) {
    fn gallons(&self) -> u32 {
        self.0.gallons() + self.1.gallons()
    }
}

impl<'a> Stowed for Vec<&'a Keg> {
    fn gallons(&self) -> u32 {
        self.len() as u32
    }
}

fn measure(what: &dyn Stowed) -> u32 {
    what.gallons()
}

// Each of these owns its trait object, which may be no more than a reference.
fn chalked(what: impl fmt::Display) -> String {
    format!("[{}]", what)
}

fn listed(what: impl fmt::Debug) -> String {
    format!("{:?}", what)
}

fn filled() -> impl Stowed {
    vec![Keg("small beer"), Keg("bitter")]
}

fn racked(tag: &Rc<String>) -> Box<dyn Stowed> {
    Box::new(Rack::Tagged(Rc::clone(tag)))
}

fn main() {
    println!("a struct in the box");
    {
        let boxed: Box<dyn Stowed> = Box::new(Keg("ale"));
        println!("  {}", boxed.gallons());
    }

    println!("a vector in the box");
    {
        let boxed: Box<dyn Stowed> = Box::new(vec![Keg("rum"), Keg("brandy")]);
        println!("  {}", boxed.gallons());
    }

    println!("a pair in the box");
    {
        let boxed: Box<dyn Stowed> = Box::new((Keg("cider"), 3));
        println!("  {}", boxed.gallons());
    }

    println!("an option in the box");
    {
        let full: Box<dyn Stowed> = Box::new(Some(Keg("perry")));
        let empty: Box<dyn Stowed> = Box::new(None::<Keg>);
        println!("  {} {}", full.gallons(), empty.gallons());
    }

    println!("a share in the box");
    let label = Rc::new(String::from("bonded"));
    {
        let boxed: Box<dyn Stowed> = Box::new(Rc::clone(&label));
        println!("  {} {}", boxed.gallons(), Rc::strong_count(&label));
    }
    println!("  {}", Rc::strong_count(&label));

    println!("an enum in the box");
    {
        let racks: Vec<Box<dyn Stowed>> = vec![
            Box::new(Rack::Bare),
            Box::new(Rack::Pair(Keg("port"), Keg("sherry"))),
            Box::new(Rack::Tagged(Rc::clone(&label))),
        ];
        let held: Vec<u32> = racks.iter().map(|rack| rack.gallons()).collect();
        println!("  {:?} {}", held, Rc::strong_count(&label));
    }
    println!("  {}", Rc::strong_count(&label));

    println!("what the box was lent");
    let lent = Keg("vinegar");
    {
        let boxed: Box<dyn Stowed + '_> = Box::new((&lent, Keg("stout")));
        println!("  {}", boxed.gallons());
        let row: Box<dyn Stowed + '_> = Box::new(vec![&lent, &lent]);
        println!("  {}", row.gallons());
    }
    println!("  the {} is still here", lent.0);

    println!("lent as a trait object");
    let shelf = vec![Keg("mead"), Keg("sack")];
    {
        let seen: &dyn Stowed = &shelf;
        println!("  {} {}", seen.gallons(), measure(seen));
        println!("  {}", measure(&(Keg("porter"), 2)));
    }
    println!("  {} on the shelf", shelf.len());

    println!("lent to one that owns its trait object");
    {
        println!("  {}", chalked(&lent));
        println!("  {}", chalked(&lent));
        println!("  {}", listed(&shelf));
        println!("  {}", listed(&(&lent, 2)));
        let marks: Vec<Box<dyn fmt::Display + '_>> =
            vec![Box::new(&lent), Box::new(Keg("gin and water")), Box::new(&lent)];
        let chalk: Vec<String> = marks.iter().map(|mark| mark.to_string()).collect();
        println!("  {:?}", chalk);
    }
    println!("  {} and {} are still here", lent, shelf.len());

    println!("given to one that owns its trait object");
    println!("  {}", chalked(Keg("rum and water")));
    println!("  {}", listed(vec![Keg("shrub")]));
    println!("  {}", listed(Some(Rc::clone(&label))));
    println!("  {}", Rc::strong_count(&label));

    println!("made by a function");
    {
        let load = filled();
        println!("  {}", load.gallons());
        let rack = racked(&label);
        println!("  {} {}", rack.gallons(), Rc::strong_count(&label));
        println!("  {}", racked(&label).gallons() + filled().gallons());
        println!("  {}", Rc::strong_count(&label));
    }
    println!("  {}", Rc::strong_count(&label));

    println!("moved out, and replaced");
    let mut hold: Vec<Box<dyn Stowed>> = Vec::new();
    hold.push(Box::new(vec![Keg("gin")]));
    hold.push(Box::new((Keg("hock"), 2)));
    hold[0] = Box::new(Rack::Pair(Keg("claret"), Keg("malmsey")));
    let taken = hold.pop();
    println!("  {}", taken.map_or(0, |load| load.gallons()));
    println!("  {} left", hold.len());
    drop(hold);
    println!("the end");
}
