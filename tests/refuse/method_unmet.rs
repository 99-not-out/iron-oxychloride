// A method that a trait gives is a method of the types that implement the
// trait. Of another type rustc says one of three things, at the name: that
// there is no such method; that there is one, behind bounds that are not
// met; or, where one trait is all that the type lacks, what that trait has
// to say of it.
use std::cell::RefCell;

struct Flint;

#[derive(Clone)]
struct Chert(u8);

#[derive(Clone)]
struct Crate<T>(T);

struct Shelf<T> {
    items: Vec<T>,
}

enum Find<T> {
    Nothing,
    One(T),
}

trait Weigh {
    fn grams(&self) -> u32;
}

impl<T: Into<u32> + Copy> Weigh for Crate<T> {
    fn grams(&self) -> u32 {
        self.0.into()
    }
}

fn cloned() {
    let flint = Flint;
    let _again = flint.clone();
    let stones = vec![Flint];
    let _more = stones.clone();
    let maybe = Some(Flint);
    let _other = maybe.clone();
    let packed = Crate(Flint);
    let _packed = packed.clone();
    let boxed = Box::new(Flint);
    let _boxed = boxed.clone();
    let pair = (Flint, 1u8);
    let _pair = pair.clone();
    let row = [Flint, Flint];
    let _row = row.clone();
    let cell = RefCell::new(Flint);
    let _cell = cell.clone();
    let _owned = flint.to_owned();
    let mut other = Flint;
    other.clone_from(&flint);
    // (a reference to it is cloned, whatever it refers to)
    let lent = &flint;
    let _still = lent.clone();
}

fn compared() {
    let a = Chert(1);
    let b = Chert(2);
    let _same = a.eq(&b);
    let _differ = a.ne(&b);
    let _under = a.lt(&b);
    let _order = a.cmp(&b);
    let _part = a.partial_cmp(&b);
    let lent = &a;
    let _lent = lent.cmp(&&b);
    let _least = a.clone().min(b.clone());
    let _most = a.clone().max(b.clone());
    let _held = a.clamp(Chert(0), b);
}

fn shown() {
    let chert = Chert(1);
    let _text = chert.to_string();
    let stones = vec![Chert(1)];
    let _texts = stones.to_string();
    let _unit = ().to_string();
}

fn missing() {
    let shelf = Shelf { items: vec![1u8] };
    shelf.dust();
    let find = Find::One(1u8);
    find.dust();
    let _none = Find::<u8>::Nothing;
    let packed = Crate("flint");
    let _grams = packed.grams();
    let far = &Flint;
    far.dust();
    let _ = shelf.items;
}

fn gone_through() {
    let flint = Flint;
    let _count = flint.count();
    let _first = flint.next();
    // (what can be gone through is told how, under the plain words)
    let maybe = Some(Chert(1));
    let _same = maybe.eq(&None);
}

// A number that nothing has given a type has the methods of the traits that
// some type it may be implements, and no others.
fn numbered() {
    let x = 1.5;
    let _order = x.cmp(&2.5);
    let y = 1.5f64;
    let _order = y.cmp(&2.5);
    let pair = (1.5, 2);
    let _order = pair.cmp(&pair);
    let row = vec![1.5, 2.5];
    let _order = row.cmp(&row);
}

// What a type lacks may be found out after the call, when it is known what
// the type is: then it is the bound that is said.
fn found_out_late() {
    let mut texts = Vec::new();
    let _text = texts.to_string();
    texts.push(1u8);
    let mut ordered = Vec::new();
    let _order = ordered.cmp(&ordered);
    ordered.push(Chert(1));
    let mut halves = Vec::new();
    let _part = halves.partial_cmp(&halves);
    halves.push(Chert(1));
    let mut same = Vec::new();
    let _same = same.eq(&same);
    same.push(Chert(1));
    let mut most = None;
    let _most = most.max(None);
    most = Some(Chert(1));
    let mut owned = None;
    let _owned = owned.to_owned();
    owned = Some(Flint);
    let mut differ = Vec::new();
    let _differ = differ.ne(&differ);
    differ.push(Chert(1));
    let mut under = Vec::new();
    let _under = under.lt(&under);
    under.push(Chert(1));
    let mut least = None;
    let _least = least.min(None);
    least = Some(Chert(1));
    let mut held = None;
    let _held = held.clamp(None, None);
    held = Some(Chert(1));
    let _ = (most, owned, least, held);
}

fn main() {
    cloned();
    compared();
    shown();
    missing();
    gone_through();
    numbered();
    found_out_late();
}
