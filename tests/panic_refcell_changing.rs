// A RefCell that has been lent out to be changed will not be lent again, not
// even to be looked at, until the first borrow is over.

use std::cell::RefCell;
use std::rc::Rc;

struct Kiln {
    heat: RefCell<u32>,
}

fn stoke(kiln: &Kiln, by: u32) -> u32 {
    let mut heat = kiln.heat.borrow_mut();
    *heat += by;
    println!("  stoked to {}", heat);
    if *heat > 900 {
        // the borrow above is still out
        return *kiln.heat.borrow();
    }
    *heat
}

fn main() {
    let kiln = Rc::new(Kiln { heat: RefCell::new(400) });
    let other = Rc::clone(&kiln);
    println!("  {}", stoke(&kiln, 300));
    println!("  {}", kiln.heat.borrow());
    println!("  {}", stoke(&other, 300));
    println!("  never printed");
}
