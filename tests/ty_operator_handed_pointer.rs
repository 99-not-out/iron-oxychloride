// An operator of the program's own is handed each operand as what its impl
// takes there. Where that is an Rc, it is the Rc: counted, kept or dropped as
// the method does with it, and not what the Rc points at.

use std::ops::{Add, AddAssign, Mul, Sub, SubAssign};
use std::rc::Rc;
use std::sync::Arc;

struct Ledger {
    owner: Rc<String>,
    total: i64,
}

// taken, used and dropped
impl AddAssign<Rc<i64>> for Ledger {
    fn add_assign(&mut self, amount: Rc<i64>) {
        self.total += *amount;
    }
}

// taken and kept
impl AddAssign<Rc<String>> for Ledger {
    fn add_assign(&mut self, owner: Rc<String>) {
        self.owner = owner;
    }
}

// lent
impl SubAssign<&Rc<i64>> for Ledger {
    fn sub_assign(&mut self, amount: &Rc<i64>) {
        self.total -= **amount * Rc::strong_count(amount) as i64;
    }
}

impl Add<Rc<i64>> for Ledger {
    type Output = i64;

    fn add(self, amount: Rc<i64>) -> i64 {
        self.total + *amount + Rc::strong_count(&amount) as i64 * 100
    }
}

impl Sub<&Rc<i64>> for &Ledger {
    type Output = i64;

    fn sub(self, amount: &Rc<i64>) -> i64 {
        self.total - **amount
    }
}

// the Rc is the one that the operator is called on
impl Mul<&Ledger> for Rc<i64> {
    type Output = (i64, usize);

    fn mul(self, ledger: &Ledger) -> (i64, usize) {
        (*self * ledger.total, Rc::strong_count(&self))
    }
}

// and the same of an Arc, and of a box
impl Add<Arc<i64>> for &Ledger {
    type Output = (i64, usize);

    fn add(self, amount: Arc<i64>) -> (i64, usize) {
        (self.total + *amount, Arc::strong_count(&amount))
    }
}

impl Add<Box<i64>> for &Ledger {
    type Output = i64;

    fn add(self, amount: Box<i64>) -> i64 {
        self.total + *amount
    }
}

fn main() {
    let shared = Rc::new(5);
    let mut ledger = Ledger { owner: Rc::new(String::from("ann")), total: 0 };

    ledger += shared.clone();
    println!("{} {}", ledger.total, Rc::strong_count(&shared));
    let moved = shared.clone();
    ledger += moved;
    println!("{} {}", ledger.total, Rc::strong_count(&shared));

    let name = Rc::new(String::from("bea"));
    ledger += name.clone();
    println!("{} {}", ledger.owner, Rc::strong_count(&name));

    let second = shared.clone();
    ledger -= &second;
    println!("{} {}", ledger.total, Rc::strong_count(&shared));
    println!("{}", &ledger - &shared);

    println!("{:?} {}", shared.clone() * &ledger, Rc::strong_count(&shared));
    let atomic = Arc::new(7);
    println!("{:?} {}", &ledger + atomic.clone(), Arc::strong_count(&atomic));
    println!("{}", &ledger + Box::new(9));

    let sum = ledger + second;
    println!("{} {} {}", sum, Rc::strong_count(&shared), Rc::strong_count(&name));
}
