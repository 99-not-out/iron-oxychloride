// A trait of the program's for every closure of a kind: `impl<F: Fn(..)>
// Trait for F`, called on the closure, through a bound, and by a trait object.
use std::rc::Rc;

trait Rate {
    fn rate(&self, of: &str) -> Result<usize, String>;
    fn twice(&self, of: &str) -> usize {
        self.rate(of).map_or(0, |n| n * 2)
    }
}

impl<T> Rate for T
where
    T: Fn(&str) -> Result<usize, String>,
{
    fn rate(&self, of: &str) -> Result<usize, String> {
        self(of)
    }
}

struct Fixed(usize);

impl Rate for Fixed {
    fn rate(&self, _: &str) -> Result<usize, String> {
        Ok(self.0)
    }
}

trait Step {
    fn step(&mut self) -> u32;
}

impl<F: FnMut() -> u32> Step for F {
    fn step(&mut self) -> u32 {
        self()
    }
}

trait Job {
    type Out;
    fn run(self) -> Self::Out;
}

impl<T, F: FnOnce() -> T> Job for F {
    type Out = T;
    fn run(self) -> T {
        self()
    }
}

struct Desk {
    rates: Vec<Box<dyn Rate>>,
    fallback: Rc<dyn Rate>,
}

fn desk(rate: impl Rate + 'static) -> Desk {
    Desk {
        rates: vec![Box::new(rate), Box::new(Fixed(3))],
        fallback: Rc::new(named),
    }
}

fn named(of: &str) -> Result<usize, String> {
    if of.is_empty() {
        Err("no name".to_string())
    } else {
        Ok(of.len())
    }
}

fn both(step: &mut impl Step) -> (u32, u32) {
    (step.step(), step.step())
}

fn through(step: &mut dyn Step) -> u32 {
    step.step() + step.step()
}

fn done<J: Job>(job: J) -> J::Out {
    job.run()
}

fn main() {
    let extra = 10;
    let by_length = move |of: &str| -> Result<usize, String> { Ok(of.len() + extra) };
    println!("{:?} {}", by_length.rate("krone"), by_length.twice("yen"));
    println!("{:?} {:?}", named.rate(""), named.rate("pound"));
    let desk = desk(by_length);
    for rate in &desk.rates {
        println!("{:?} {}", rate.rate("franc"), rate.twice("mark"));
    }
    println!(
        "{:?} {}",
        desk.fallback.rate(""),
        desk.fallback.twice("peso")
    );
    let lent: &dyn Rate = &named;
    println!("{:?}", lent.rate("lira"));

    let mut n = 0;
    let mut count = || {
        n += 1;
        n
    };
    println!("{:?} {}", both(&mut count), count.step());
    println!("{} {n}", through(&mut count));
    let kept = String::from("rope");
    println!("{} {}", done(move || kept + "s"), done(|| 7));
}
