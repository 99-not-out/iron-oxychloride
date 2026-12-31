// What is made a trait object implements the trait with what the object's type
// says that the trait is given; and an object of one is none of another.

trait Listener<E> {
    fn hear(&self, event: &E) -> bool;
}

trait Feed {
    type Item;
    fn pull(&self) -> Option<Self::Item>;
}

struct Porch(u8);

impl Listener<u8> for Porch {
    fn hear(&self, event: &u8) -> bool {
        self.0 == *event
    }
}

impl Feed for Porch {
    type Item = u8;
    fn pull(&self) -> Option<u8> {
        Some(self.0)
    }
}

fn of_another_event() {
    let porch: Box<dyn Listener<u16>> = Box::new(Porch(1));
    porch.hear(&1);
}

fn of_another_item() {
    let porch: Box<dyn Feed<Item = char>> = Box::new(Porch(1));
    porch.pull();
}

fn lent() {
    let porch = Porch(2);
    let _: &dyn Listener<String> = &porch;
}

fn given_back() -> impl Feed<Item = String> {
    Porch(3)
}

fn main() {
    of_another_event();
    of_another_item();
    lent();
    given_back();
}
