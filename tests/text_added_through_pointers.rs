// Text that is added to other text is lent through whatever holds it: an Rc,
// a RefCell's guard, a Box of one, a Cow.

use std::borrow::Cow;
use std::cell::RefCell;
use std::rc::Rc;
use std::sync::{Arc, Mutex};

fn main() {
    let shared: Rc<str> = "rc".into();
    let kept = Rc::new(String::from("kept"));
    let mut text = String::from("<");
    text += &shared;
    text += &kept;
    println!("{text}");
    println!("{}", text.clone() + &shared + &kept);

    let boxed: Box<Rc<str>> = Box::new(shared.clone());
    text += &boxed;
    println!("{text}");

    let cell = RefCell::new(String::from("cell"));
    text += &cell.borrow();
    println!("{}", text.clone() + &cell.borrow());

    let lock = Arc::new(Mutex::new(String::from("lock")));
    text += &lock.lock().unwrap();
    println!("{text}");

    let cow: Cow<str> = "cow".into();
    text += &cow;
    text = text + &cow + ">";
    println!("{text} {shared} {kept} {cow}");
}
