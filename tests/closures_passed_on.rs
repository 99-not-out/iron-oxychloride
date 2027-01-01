// A closure that is handed a function or a closure of somebody else's and
// passes it on takes it along, as it would any other value that it gives
// away: the closure may then outlive the function that it was made in.

fn twice(mut f: impl FnMut() -> u32) -> u32 {
    f() + f()
}

fn apply<F: FnOnce(u32) -> u32>(f: F, n: u32) -> u32 {
    f(n)
}

fn later(f: impl FnMut() -> u32 + 'static) -> Box<dyn FnOnce() -> u32> {
    Box::new(|| twice(f))
}

fn named_later<F>(f: F) -> impl FnOnce(u32) -> u32
where
    F: FnOnce(u32) -> u32,
{
    |n| apply(f, n) + 1
}

fn kept(f: Box<dyn Fn(u32) -> u32>) -> Box<dyn FnOnce(u32) -> u32> {
    Box::new(|n| apply(f, n))
}

fn all_of(steps: Vec<fn(u32) -> u32>) -> impl FnOnce(u32) -> u32 {
    |n| steps.into_iter().fold(n, |n, step| step(n))
}

fn double(n: u32) -> u32 {
    n * 2
}

// What can be called may be in a box, wherever a closure is asked for.
struct Bell {
    name: &'static str,
}

impl Drop for Bell {
    fn drop(&mut self) {
        println!("the {} bell is put away", self.name);
    }
}

struct Watch<F: FnMut(u32) -> u32> {
    strike: F,
}

impl<F: FnMut(u32) -> u32> Watch<F> {
    fn new(strike: F) -> Self {
        Watch { strike }
    }

    fn hours(&mut self, hours: &[u32]) -> Vec<u32> {
        hours.iter().map(|&hour| (self.strike)(hour)).collect()
    }
}

fn boxed() {
    let bell = Bell { name: "fog" };
    let ring: Box<dyn Fn(u32) -> u32> = Box::new(move |n| n * bell.name.len() as u32);
    println!("{}", apply(ring, 5));
    println!("rung");

    let mut sum = 0;
    let mut running: Box<dyn FnMut(u32) -> u32> = Box::new(move |n| {
        sum += n;
        sum
    });
    println!("{}", apply(&mut running, 2));
    println!("{:?}", Watch::new(running).hours(&[1, 2, 3]));

    let scale: Box<dyn Fn(u32) -> u32> = Box::new(|n| n * 10);
    let deep: Box<dyn FnMut(&u32) -> bool> = Box::new(|n| *n > 10);
    let depths: Vec<u32> = (1..4).map(scale).filter(deep).collect();
    println!("{depths:?}");

    let last: Box<dyn FnOnce() -> String> = Box::new(|| "none".to_string());
    println!("{}", depths.first().map(u32::to_string).unwrap_or_else(last));
    let job: Box<dyn FnOnce() -> usize + Send> = Box::new(move || depths.len());
    println!("{:?}", std::thread::spawn(job).join().ok());
}

fn main() {
    let mut count = 0;
    let counter = move || {
        count += 1;
        count
    };
    println!("{}", later(counter)());

    let by = 10;
    println!("{}", named_later(move |n| n * by)(4));
    println!("{}", named_later(double)(4));
    println!("{}", kept(Box::new(move |n| n + by))(5));
    println!("{}", all_of(vec![double, double, |n| n + 1])(3));
    boxed();
}
