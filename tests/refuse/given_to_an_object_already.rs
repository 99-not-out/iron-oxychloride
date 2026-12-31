// An impl for a trait object of what its trait asks of every implementor: the
// object has that as it is.

use std::fmt;

trait Named: fmt::Display {
    fn name(&self) -> String;
}

trait Titled: Named {}

impl fmt::Display for dyn Named {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(&self.name())
    }
}

impl Named for dyn Titled {
    fn name(&self) -> String {
        "titled".to_string()
    }
}

impl fmt::Debug for dyn Named {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "Named({})", self.name())
    }
}

fn main() {}
