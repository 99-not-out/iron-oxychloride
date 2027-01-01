// A box of a trait object is a value like any other: it may have traits of its
// own, by an impl for the box or for whatever has the object's trait, and so be
// made an object again. And an object's own methods come before those that
// another trait gives it.

use std::any::Any;
use std::fmt::Debug;

trait Gauge: Send {
    fn level(&self) -> i32;
}
trait Shown {
    fn shown(&self) -> String;
}

struct Tank(i32);
impl Gauge for Tank {
    fn level(&self) -> i32 {
        self.0
    }
}
impl Drop for Tank {
    fn drop(&mut self) {
        println!("drained {}", self.0);
    }
}

// What is in the box is asked, and the box is one of those that are `Shown`.
impl Gauge for Box<dyn Gauge> {
    fn level(&self) -> i32 {
        (**self).level() + 100
    }
}
impl<G: Gauge> Shown for G {
    fn shown(&self) -> String {
        format!("level {}", self.level())
    }
}

fn panel(gauge: Box<dyn Gauge>) -> Box<dyn Shown> {
    Box::new(gauge)
}

struct Kept {
    part: Box<dyn Any + Send>,
    name: &'static str,
}

impl Kept {
    fn new<T: Debug + Send + 'static>(part: Box<dyn Holds<T>>) -> Kept {
        Kept {
            part: Box::new(part),
            name: "holds",
        }
    }
}

trait Holds<T>: Send {
    fn held(&self) -> T;
}
impl Holds<u8> for Tank {
    fn held(&self) -> u8 {
        self.0 as u8
    }
}

// Two traits with a method of one name, each there for the other.
trait Plain<T> {
    fn close(&self) -> u8 {
        1
    }
    fn put(&self, item: &T) -> String;
}
trait Lent<T> {
    fn close(&self) -> Box<u8>;
    fn put(&self, item: &T) -> Box<String>;
}
impl<T, P: Plain<T>> Lent<T> for P {
    fn close(&self) -> Box<u8> {
        Box::new(Plain::close(self) + 1)
    }
    fn put(&self, item: &T) -> Box<String> {
        Box::new(Plain::put(self, item))
    }
}
impl<T> Plain<T> for dyn Lent<T> + '_ {
    fn put(&self, item: &T) -> String {
        format!("({})", Lent::put(self, item))
    }
}

struct Text;
impl Plain<u8> for Text {
    fn put(&self, item: &u8) -> String {
        item.to_string()
    }
}

fn closed<K, V>(keys: &dyn Lent<K>, values: &dyn Lent<V>) -> u8 {
    *keys.close() + *values.close()
}
fn put_by<P: Plain<u8> + ?Sized>(by: &P) -> String {
    format!("{}{}", by.put(&7), by.close())
}

fn main() {
    println!("{}", Tank(1).shown());
    let shown = panel(Box::new(Tank(2)));
    println!("{}", shown.shown());
    drop(shown);

    let gauge: Box<dyn Gauge> = Box::new(Tank(3));
    let any: Box<dyn Any> = Box::new(gauge);
    println!("{} {}", any.is::<Tank>(), any.is::<Box<dyn Gauge>>());
    let gauge = any.downcast::<Box<dyn Gauge>>().unwrap();
    println!("{} {}", gauge.level(), (**gauge).level());

    let kept = Kept::new::<u8>(Box::new(Tank(4)));
    let held = kept
        .part
        .downcast_ref::<Box<dyn Holds<u8>>>()
        .map(|part| part.held());
    println!(
        "{} {held:?} {}",
        kept.name,
        kept.part.is::<Box<dyn Holds<u16>>>()
    );

    let lent: Box<dyn Lent<u8>> = Box::new(Text);
    println!(
        "{} {} {}",
        closed(&*lent, &Text),
        lent.put(&5),
        lent.close()
    );
    println!("{} {}", put_by(&*lent), put_by(&Text));
}
