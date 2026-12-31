//! A journal. (`log` is a name of Common Lisp's, too.)

use std::cell::RefCell;
use std::rc::Rc;

#[derive(Debug, Clone, Default)]
pub struct Journal(Rc<RefCell<Vec<String>>>);

impl Journal {
    pub fn write(&self, line: impl Into<String>) {
        self.0.borrow_mut().push(line.into());
    }

    pub fn read<R>(&self, with: impl FnOnce(&[String]) -> R) -> R {
        with(&self.0.borrow())
    }
}
