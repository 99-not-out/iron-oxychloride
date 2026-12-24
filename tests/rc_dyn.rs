// An Rc behind a trait object: it shows as what it points to, it answers to the traits that are
// implemented for it, and the trait object is one owner of it when it holds it by value.

use std::fmt::{Debug, Display};
use std::rc::Rc;

trait Sounded {
    fn fathoms(&self) -> usize;
}

impl Sounded for Rc<String> {
    fn fathoms(&self) -> usize {
        self.len() + Rc::strong_count(self)
    }
}

impl Sounded for Rc<Vec<u32>> {
    fn fathoms(&self) -> usize {
        self.iter().sum::<u32>() as usize
    }
}

fn lent(what: &dyn Display) -> String {
    format!("<{}>", what)
}

fn kept(what: impl Display) -> String {
    format!("<{:>8}>", what)
}

fn looked_at(what: &dyn Debug) -> String {
    format!("{:?}", what)
}

fn deepest(marks: &[Box<dyn Sounded>]) -> usize {
    marks.iter().map(|mark| mark.fathoms()).max().unwrap_or(0)
}

fn main() {
    let shoal = Rc::new(String::from("Longsand"));
    let depth = Rc::new(42u8);
    let rise = Rc::new(2.5f64);

    println!("shown as it is");
    println!("  {} {} {}", shoal, depth, rise);
    println!("  {:>9}|{:<4}|{:6.2}|", shoal, depth, rise);

    println!("shown through a reference to a trait object");
    println!("  {} {} {}", lent(&shoal), lent(&depth), lent(&rise));
    println!("  {} {}", looked_at(&shoal), looked_at(&depth));
    println!("  {}", Rc::strong_count(&shoal));

    println!("shown by one that is given it");
    println!("  {}", kept(Rc::clone(&shoal)));
    println!("  {}", kept(Rc::new('x')));
    println!("  {}", kept(Rc::new(true)));
    println!("  {}", kept(&shoal));
    println!("  {}", Rc::strong_count(&shoal));

    println!("in a box");
    {
        let boxed: Box<dyn Display> = Box::new(Rc::clone(&shoal));
        println!("  {} {}", boxed, Rc::strong_count(&shoal));
        let words: Vec<Box<dyn Display>> =
            vec![Box::new(Rc::clone(&shoal)), Box::new(7), Box::new(Rc::clone(&depth))];
        let said: Vec<String> = words.iter().map(|word| word.to_string()).collect();
        println!("  {:?} {} {}", said, Rc::strong_count(&shoal), Rc::strong_count(&depth));
    }
    println!("  {} {}", Rc::strong_count(&shoal), Rc::strong_count(&depth));

    println!("one inside another");
    let twice = Rc::new(Rc::clone(&shoal));
    println!("  {} {} {}", twice, lent(&twice), Rc::strong_count(&shoal));
    drop(twice);
    println!("  {}", Rc::strong_count(&shoal));

    println!("a trait of its own");
    let soundings = Rc::new(vec![3, 9, 4]);
    println!("  {} {}", shoal.fathoms(), soundings.fathoms());
    {
        let seen: &dyn Sounded = &shoal;
        println!("  {} {}", seen.fathoms(), Rc::strong_count(&shoal));
        let marks: Vec<Box<dyn Sounded>> =
            vec![Box::new(Rc::clone(&shoal)), Box::new(Rc::clone(&soundings))];
        println!("  {} {}", deepest(&marks), Rc::strong_count(&soundings));
    }
    println!("  {} {}", Rc::strong_count(&shoal), Rc::strong_count(&soundings));
}
