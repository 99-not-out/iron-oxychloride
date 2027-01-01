// A trait whose methods a pointer to an object has as well, by an impl of the
// program's for the pointer; and one for every `&A`, each of whose methods from
// the trait asks for a `&&A`.

use std::fmt::Debug;
use std::rc::Rc;
use std::sync::Arc;

trait Scan {
    fn start(&self) -> u32;
    fn run<B: Debug>(&self, with: B) -> String
    where
        Self: Sized,
    {
        format!("{} {:?}", self.start(), with)
    }
    fn twice(&self) -> u32 {
        self.start() * 2
    }
}
trait Shared: Scan + Debug + Send + Sync {}

#[derive(Debug)]
struct One(u32);
impl Scan for One {
    fn start(&self) -> u32 {
        self.0
    }
}
impl Shared for One {}
impl Scan for Arc<dyn Shared> {
    fn start(&self) -> u32 {
        (**self).start() + 100
    }
}

struct Holder {
    scan: Arc<dyn Shared>,
}

// What is returned in a tuple is made an object where it is written.
fn made(n: u32) -> (Arc<dyn Shared>, Rc<dyn Scan>, usize) {
    (Arc::new(One(n)), Rc::new(One(n + 1)), 7)
}

fn started<S: Scan>(scan: &S) -> u32 {
    scan.start()
}

trait Find {
    fn at(&self) -> u32;
    fn find(&self, n: u32) -> u32 {
        // (`&self`, and not `self`: what is looked in is a `&Self`)
        look_in(&self, n)
    }
    fn named(&self) -> String {
        format!("<{}>", self.find(1))
    }
}

fn look_in<F: Find + ?Sized>(within: &F, n: u32) -> u32 {
    within.at() + n
}

impl<F: Find + ?Sized> Find for &F {
    fn at(&self) -> u32 {
        (**self).at() + 10
    }
}
impl<F: Find + ?Sized> Find for Box<F> {
    fn at(&self) -> u32 {
        (**self).at() + 100
    }
}
impl Find for One {
    fn at(&self) -> u32 {
        self.0
    }
}

fn all<F: Find>(within: F) -> String {
    within.named()
}

fn main() {
    let holder = Holder {
        scan: Arc::new(One(3)),
    };
    println!("{} {}", holder.scan.run("x"), holder.scan.twice());
    println!("{} {}", holder.scan.start(), started(&holder.scan));
    let (shared, scan, n) = made(5);
    println!("{} {} {}", shared.twice(), scan.twice(), n);

    let one = One(1);
    println!("{} {} {}", one.find(4), (&one).find(4), (&&one).named());
    println!("{} {}", all(&&&one), all(Box::new(&one)));
    let object: Box<dyn Find> = Box::new(Box::new(&one));
    println!("{} {}", object.named(), object.find(3));
    let object: &dyn Find = &&&one;
    println!("{}", object.named());
}
