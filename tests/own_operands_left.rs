// What a call, a tuple, an array or a struct was to be made of is worked out
// a part at a time. When a later part leaves, by `?`, `return`, `break`,
// `continue` or a panic, the parts that were ready are dropped: no borrow
// stays behind, no count stays too high, and nothing is dropped twice.

use std::cell::{RefCell, RefMut};
use std::ops::Add;
use std::rc::Rc;
use std::sync::{Mutex, MutexGuard};

struct Cask(&'static str);

impl Drop for Cask {
    fn drop(&mut self) {
        println!("  {} is emptied", self.0);
    }
}

impl Cask {
    fn topped(self, by: u32) -> u32 {
        self.0.len() as u32 + by
    }
}

impl Add<u32> for Cask {
    type Output = u32;
    fn add(self, more: u32) -> u32 {
        self.0.len() as u32 + more
    }
}

fn brim(name: &'static str) -> Cask {
    println!("  {} is filled", name);
    Cask(name)
}

struct Cellar {
    left: Cask,
    count: u32,
    right: Cask,
}

struct Stake {
    of: Rc<String>,
    part: u32,
}

fn measure(known: bool) -> Option<u32> {
    if known {
        Some(4)
    } else {
        None
    }
}

fn gauged(text: &str) -> Result<u32, String> {
    text.parse::<u32>().map_err(|_| format!("{:?} is no measure", text))
}

fn spoiled() -> u32 {
    panic!("the cask is spoiled")
}

fn rack(cask: Cask, by: u32) -> u32 {
    println!("  {} is racked", cask.0);
    by
}

fn stack(under: Cask, noted: &Cask, by: u32, over: Cask) -> u32 {
    println!("  {} under {}, by {}", under.0, over.0, noted.0);
    by
}

// a call: an argument that is a value just made, and one that was in a variable
fn racked(first: bool, second: bool) -> Option<u32> {
    let _floor = brim("the floor");
    let kept = brim("the keeper");
    let _roof = brim("the roof");
    let total = rack(brim("the first"), measure(first)?) + rack(kept, measure(second)?);
    Some(total)
}

// what is made on the way, and what is given away, go in the order they came
fn stacked(known: bool) -> Option<u32> {
    let last = brim("the last");
    Some(stack(brim("the lower"), &brim("the label"), measure(known)?, last))
}

// a struct, its fields written in another order than they were declared in
fn dug(text: &str) -> Result<Cellar, String> {
    let _door = brim("the door");
    Ok(Cellar { right: brim("the right"), left: brim("the left"), count: gauged(text)? })
}

// and one that takes the rest from another
fn dug_again(text: &str) -> Result<Cellar, String> {
    let old = Cellar { left: brim("an old left"), count: 1, right: brim("an old right") };
    Ok(Cellar { left: brim("a new left"), count: gauged(text)?, ..old })
}

fn paired(known: bool) -> u32 {
    let pair = (brim("one of a pair"), if known { 2 } else { return 0 });
    pair.1
}

fn rowed(known: bool) -> Option<usize> {
    let row = [brim("a"), brim("b"), Cask(if measure(known)? > 0 { "c" } else { "d" })];
    Some(row.len())
}

fn shelved(known: bool) -> Option<usize> {
    let shelf = vec![brim("high"), brim("low"), Cask(if measure(known)? > 0 { "c" } else { "d" })];
    Some(shelf.len())
}

fn boxed(known: bool) -> Option<Box<(Cask, u32)>> {
    Some(Box::new((brim("the boxed"), measure(known)?)))
}

// the receiver of a method that takes it, and the operand of an operator
fn topped(known: bool) -> Option<u32> {
    Some(brim("the topped").topped(measure(known)?) + (brim("the added") + measure(known)?))
}

// what a guard was lent is given back
fn tally(mut book: RefMut<Vec<u32>>, by: u32) {
    book.push(by);
}

fn entered(book: &RefCell<Vec<u32>>, known: bool) -> Option<()> {
    tally(book.borrow_mut(), measure(known)?);
    Some(())
}

fn counted(mut count: MutexGuard<u32>, by: u32) {
    *count += by;
}

fn locked(count: &Mutex<u32>, known: bool) -> Option<()> {
    counted(count.lock().unwrap(), measure(known)?);
    Some(())
}

fn staked(owner: &Rc<String>, text: &str) -> Result<Stake, String> {
    Ok(Stake { of: Rc::clone(owner), part: gauged(text)? })
}

// an argument is worked out once, and in its turn, whatever becomes of it
fn turn(n: &mut u32) -> u32 {
    *n += 1;
    println!("  turn {}", n);
    *n
}

fn in_turn(known: bool) -> Option<u32> {
    let mut n = 0;
    let mut cask = brim("the early");
    let by = stack(
        cask,
        &Cask("no label"),
        {
            cask = brim("the late");
            turn(&mut n) + measure(known)?
        },
        brim("the upper"),
    );
    println!("  {} is still here", cask.0);
    Some(by + turn(&mut n))
}

fn main() {
    println!("a call");
    println!("{:?}", racked(true, true));
    println!("{:?}", racked(false, true));
    println!("{:?}", racked(true, false));

    println!("in the order they came");
    println!("{:?}", stacked(true));
    println!("{:?}", stacked(false));

    println!("a struct");
    println!("{:?}", dug("7").map(|cellar| cellar.count + (cellar.left.0.len() + cellar.right.0.len()) as u32));
    println!("{:?}", dug("seven").map(|cellar| cellar.count));
    println!("{:?}", dug_again("7").map(|cellar| cellar.count));
    println!("{:?}", dug_again("seven").map(|cellar| cellar.count));

    println!("a tuple, an array, a Vec");
    println!("{}", paired(true));
    println!("{}", paired(false));
    println!("{:?}", rowed(true));
    println!("{:?}", rowed(false));
    println!("{:?}", shelved(true));
    println!("{:?}", shelved(false));
    println!("{:?}", boxed(true).map(|both| both.1));
    println!("{:?}", boxed(false).map(|both| both.1));

    println!("a receiver, an operand");
    println!("{:?}", topped(true));
    println!("{:?}", topped(false));

    println!("a loop that is left");
    let mut casks: Vec<(Cask, u32)> = Vec::new();
    for n in 0..4 {
        casks.push((
            brim("one more"),
            if n == 1 {
                continue;
            } else if n == 3 {
                break;
            } else {
                n
            },
        ));
    }
    println!("{}", casks.len());
    drop(casks);

    println!("guards");
    let book = RefCell::new(vec![1]);
    println!("{:?} {:?}", entered(&book, true), entered(&book, false));
    println!("{}", book.try_borrow_mut().is_ok());
    book.borrow_mut().push(9);
    println!("{:?}", book.borrow());
    let count = Mutex::new(1);
    println!("{:?} {:?}", locked(&count, true), locked(&count, false));
    let free = count.try_lock().is_ok();
    println!("{} {:?}", free, count.lock().map(|n| *n).ok());

    println!("counts");
    let owner = Rc::new(String::from("the house"));
    for text in ["3", "three", "4", "four"] {
        match staked(&owner, text) {
            Ok(stake) => println!("  {} of {}, held by {}", stake.part, stake.of, Rc::strong_count(&owner)),
            Err(why) => println!("  {}", why),
        }
    }
    println!("{}", Rc::strong_count(&owner));
    println!("{:?}", Rc::try_unwrap(owner).ok());

    println!("each in its turn");
    println!("{:?}", in_turn(true));
    println!("{:?}", in_turn(false));

    println!("a panic");
    let caught = std::panic::catch_unwind(|| {
        let _ground = brim("the ground");
        rack(brim("the unlucky"), spoiled())
    });
    println!("{}", caught.is_err());
    let caught = std::panic::catch_unwind(|| {
        let shelf = vec![brim("x"), brim("y"), Cask(if spoiled() > 0 { "z" } else { "w" })];
        shelf.len()
    });
    println!("{}", caught.is_err());
    let caught = std::panic::catch_unwind(|| {
        let cellar = Cellar { left: brim("the west"), count: spoiled(), right: brim("the east") };
        cellar.count
    });
    println!("{}", caught.is_err());
    println!("the end");
}
