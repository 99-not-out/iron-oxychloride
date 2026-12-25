// A RefCell that is being looked at will not be lent out to be changed: the
// second borrow is a panic. On its way out the panic drops each guard, and so
// what a Drop sees on the way is a cell that has been given back.

use std::cell::RefCell;

struct Keeper<'a> {
    name: &'static str,
    ledger: &'a RefCell<Vec<u32>>,
}

impl Drop for Keeper<'_> {
    fn drop(&mut self) {
        let free = self.ledger.try_borrow_mut().is_ok();
        println!("  {} goes, and the ledger is {}", self.name, if free { "free" } else { "out" });
    }
}

fn enter(ledger: &RefCell<Vec<u32>>, amount: u32) {
    let _inner = Keeper { name: "the clerk", ledger };
    let page = ledger.borrow();
    println!("  {} entries before {}", page.len(), amount);
    ledger.borrow_mut().push(amount);
    println!("  never printed: {}", page.len());
}

fn main() {
    let ledger = RefCell::new(vec![12, 7]);
    let _outer = Keeper { name: "the bursar", ledger: &ledger };
    ledger.borrow_mut().push(3);
    enter(&ledger, 40);
    println!("  never printed");
}
