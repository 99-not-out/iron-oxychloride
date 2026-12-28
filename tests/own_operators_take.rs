// An operator of the program's own is handed each operand as what its
// method takes: an `Rc` as the Rc, which is the method's from then on.

use std::ops::{Add, AddAssign, Neg, Sub};
use std::rc::Rc;

struct Plot {
    acres: u32,
}

impl Drop for Plot {
    fn drop(&mut self) {
        println!("  a plot of {} acres is given up", self.acres);
    }
}

struct Estate {
    held: Vec<Rc<Plot>>,
    acres: u32,
}

impl AddAssign<Rc<Plot>> for Estate {
    fn add_assign(&mut self, plot: Rc<Plot>) {
        self.acres += plot.acres;
        self.held.push(plot);
    }
}

impl AddAssign<&Rc<Plot>> for Estate {
    fn add_assign(&mut self, plot: &Rc<Plot>) {
        self.acres += plot.acres;
        self.held.push(Rc::clone(plot));
    }
}

struct Survey(u32);

impl Add<Rc<Plot>> for Survey {
    type Output = Survey;
    fn add(self, plot: Rc<Plot>) -> Survey {
        Survey(self.0 + plot.acres)
    }
}

impl Sub<&Rc<Plot>> for Survey {
    type Output = Survey;
    fn sub(self, plot: &Rc<Plot>) -> Survey {
        Survey(self.0 - plot.acres + 1000 * Rc::strong_count(plot) as u32)
    }
}

// one that takes anything, and keeps it
struct Bundle<T>(Vec<T>);

impl<T> Add<T> for Bundle<T> {
    type Output = Bundle<T>;
    fn add(mut self, one: T) -> Bundle<T> {
        self.0.push(one);
        self
    }
}

struct Deed(Rc<Plot>);

impl Neg for Deed {
    type Output = Rc<Plot>;
    fn neg(self) -> Rc<Plot> {
        self.0
    }
}

fn main() {
    let meadow = Rc::new(Plot { acres: 40 });
    let mut estate = Estate { held: Vec::new(), acres: 0 };

    println!("added to, with `+=`:");
    estate += Rc::clone(&meadow);
    println!("  {} acres, the meadow held {} times", estate.acres, Rc::strong_count(&meadow));
    let again = Rc::clone(&meadow);
    estate += again;
    println!("  {} acres, the meadow held {} times", estate.acres, Rc::strong_count(&meadow));
    estate += &meadow;
    println!("  {} acres, the meadow held {} times", estate.acres, Rc::strong_count(&meadow));

    println!("added, with `+`:");
    let survey = Survey(1) + Rc::clone(&meadow);
    println!("  {} acres, the meadow held {} times", survey.0, Rc::strong_count(&meadow));
    let lent = Rc::clone(&meadow);
    let survey = survey + lent;
    println!("  {} acres, the meadow held {} times", survey.0, Rc::strong_count(&meadow));
    let survey = survey + Rc::new(Plot { acres: 9 });
    println!("  {} acres", survey.0);

    println!("taken off, with `-`, which is only shown it:");
    let survey = survey - &meadow;
    println!("  {}, the meadow held {} times", survey.0, Rc::strong_count(&meadow));

    println!("kept, by an operator that takes anything:");
    let bundle = Bundle(Vec::new()) + Rc::clone(&meadow);
    let one_more = Rc::clone(&meadow);
    let bundle = bundle + one_more;
    println!("  {} in the bundle, the meadow held {} times", bundle.0.len(), Rc::strong_count(&meadow));
    drop(bundle);
    println!("  the meadow held {} times", Rc::strong_count(&meadow));

    println!("handed back, by `-` in front:");
    let back = -Deed(Rc::clone(&meadow));
    println!("  {} acres, the meadow held {} times", back.acres, Rc::strong_count(&meadow));
    drop(back);

    println!("the estate is broken up:");
    drop(estate);
    println!("  the meadow held {} time", Rc::strong_count(&meadow));
}
