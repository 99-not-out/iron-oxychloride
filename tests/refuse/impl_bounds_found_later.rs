// A method of an impl that asks something of the type's parameter. Where the
// type is known when the method is called, there is no such method for it
// (E0599); where it is only found out after, it is the bound that is not met
// (E0277), of a type of the program's as of one of the library's.

struct Crate<T>(Vec<T>);

impl<T: Ord> Crate<T> {
    fn top(&self) -> usize {
        self.0.len()
    }
}

#[derive(Clone)]
struct Pebble;

fn known() {
    let c = Crate(vec![Pebble]);
    c.top();
}

fn found_later() {
    let mut c = Crate(Vec::new());
    c.top();
    c.0.push(Pebble);
}

fn of_the_library_known() {
    let mut row = vec![Pebble];
    row.dedup();
}

fn of_the_library_found_later() {
    let mut row = Vec::new();
    row.dedup();
    row.push(Pebble);
}

fn main() {}
