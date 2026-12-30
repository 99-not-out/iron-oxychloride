// The `clone` that a derive writes, over whatever the fields are: a type with
// a `clone` of its own, a Box, an Rc and a Weak, a String, a range, a function,
// a type parameter; the variants of an enum, and one that holds itself; what is
// `Copy`. And the copies that the library makes of such values: `fill`, a set,
// a heap, a list, what an Rc or a RefCell holds.

use std::cell::{Cell, RefCell};
use std::collections::{BTreeSet, BinaryHeap, HashMap, HashSet, LinkedList};
use std::marker::PhantomData;
use std::ops::Range;
use std::rc::{Rc, Weak};

// A mould makes copies of what was pressed into it: each knows which cast it is.
#[derive(Debug, PartialEq, Eq, Hash, PartialOrd, Ord)]
struct Cast {
    of: &'static str,
    number: u32,
}

impl Clone for Cast {
    fn clone(&self) -> Cast {
        Cast { of: self.of, number: self.number + 1 }
    }
}

fn cast(of: &'static str) -> Cast {
    Cast { of, number: 0 }
}

trait Tool {
    fn name(&self) -> String;
    fn boxed(&self) -> Box<dyn Tool>;
}

#[derive(Clone)]
struct Chisel {
    width: u8,
    made: Cast,
}

impl Tool for Chisel {
    fn name(&self) -> String {
        format!("chisel {} ({})", self.width, self.made.number)
    }
    fn boxed(&self) -> Box<dyn Tool> {
        Box::new(self.clone())
    }
}

#[derive(Debug, Clone, PartialEq)]
enum Tree<T> {
    Leaf(T),
    Fork(Box<Tree<T>>, Box<Tree<T>>),
    Bare,
}

#[derive(Debug, Clone, Copy, PartialEq)]
struct Point {
    x: i32,
    y: i32,
}

#[derive(Debug, Clone, Copy, PartialEq)]
enum Side {
    Left,
    Right,
    At(Point),
}

#[derive(Debug, Clone, Copy, PartialEq)]
struct Pair<T>(T, T);

#[derive(Debug, Clone)]
struct Unit;

#[derive(Debug, Clone)]
struct Tagged<T> {
    tag: PhantomData<T>,
    span: Range<usize>,
    step: fn(u32) -> u32,
    text: String,
    boxed: Box<str>,
    shared: Rc<str>,
}

#[derive(Debug, Clone)]
struct Linked {
    strong: Rc<RefCell<Vec<Cast>>>,
    weak: Weak<RefCell<Vec<Cast>>>,
    count: Rc<Cell<u32>>,
    maybe: Option<Rc<Cast>>,
}

struct Noisy(&'static str);

impl Drop for Noisy {
    fn drop(&mut self) {
        println!("  drop {}", self.0);
    }
}

impl Clone for Noisy {
    fn clone(&self) -> Noisy {
        println!("  clone {}", self.0);
        Noisy(self.0)
    }
}

#[derive(Clone)]
struct Crate {
    inside: Noisy,
    more: Vec<Noisy>,
}

struct Stack<T> {
    items: Vec<T>,
    clones: u32,
}

impl<T: Clone> Clone for Stack<T> {
    fn clone(&self) -> Stack<T> {
        Stack { items: self.items.clone(), clones: self.clones + 1 }
    }
}

fn numbers(casts: &[Cast]) -> Vec<u32> {
    casts.iter().map(|c| c.number).collect()
}

fn add_one(n: u32) -> u32 {
    n + 1
}

fn main() {
    let mut row = vec![cast("a"), cast("b"), cast("c")];
    row.fill(cast("f"));
    row[0].number += 50;
    println!("{:?}", numbers(&row));
    let mut names = vec![String::new(); 3];
    names.fill(String::from("x"));
    names[0].push('y');
    println!("{:?}", names);
    let mut target = cast("t");
    target.clone_from(&cast("s"));
    let mut slots = [cast("p"), cast("q")];
    slots.clone_from_slice(&[cast("r"), cast("s")]);
    println!("{:?} {:?}", target, numbers(&slots));
    let mut some = Some(cast("o"));
    some.clone_from(&Some(cast("n")));
    println!("{:?}", some);

    let set: BTreeSet<Cast> = [cast("a"), cast("b")].into_iter().collect();
    let hashed: HashSet<Cast> = [cast("h")].into_iter().collect();
    let keyed: HashMap<Cast, Cast> = [(cast("k"), cast("v"))].into_iter().collect();
    let heap: BinaryHeap<Cast> = [cast("x"), cast("y")].into_iter().collect();
    let list: LinkedList<Cast> = [cast("l")].into_iter().collect();
    println!("{:?} {:?}", set.clone(), hashed.clone());
    println!("{:?} {:?} {:?}", keyed.clone(), heap.clone().into_sorted_vec(), list.clone());
    let shared = Rc::new(vec![cast("m")]);
    println!("{:?} {:?}", numbers(&(*shared).clone()), numbers(&shared.as_ref().clone()));
    println!("{:?} {}", numbers(&Rc::unwrap_or_clone(Rc::clone(&shared))), Rc::strong_count(&shared));
    let cell = RefCell::new(vec![cast("c")]);
    println!("{:?} {:?}", numbers(&cell.borrow().clone()), Cell::new(Point { x: 1, y: 2 }).clone());
    let first = Some(&row[0]);
    let mut owned = cast("w");
    println!("{:?} {:?}", first.cloned().map(|c| c.number), Some(&mut owned).cloned());
    println!("{:?}", row.iter().rev().cloned().map(|c| c.number).collect::<Vec<_>>());
    println!("{:?}", numbers(&row[1..].to_vec()));
    println!("{:?}", [cast("j"), cast("k")].to_owned().map(|c| c.number));

    let chisel = Chisel { width: 6, made: cast("steel") };
    let tool: Box<dyn Tool> = Box::new(chisel.clone());
    let again = tool.boxed();
    println!("{} | {} | {}", chisel.name(), tool.name(), again.name());

    let tree = Tree::Fork(Box::new(Tree::Leaf(cast("leaf"))), Box::new(Tree::Fork(Box::new(Tree::Bare), Box::new(Tree::Leaf(cast("deep"))))));
    println!("{:?}", tree.clone());
    println!("{:?} {}", Tree::Leaf(vec![1u8, 2]).clone(), tree == tree.clone());
    let at = Side::At(Point { x: 3, y: 4 });
    let mut moved = at.clone();
    if let Side::At(p) = &mut moved {
        p.x = 30;
    }
    println!("{:?} {:?} {:?} {:?}", at, moved, Side::Left.clone(), Pair(Side::Right, at).clone());
    let pair = Pair(cast("u"), cast("v"));
    let mut twin = Pair(Point { x: 1, y: 1 }, Point { x: 2, y: 2 });
    let kept = twin;
    twin.0.x = 9;
    println!("{:?} {:?} {:?} {:?}", pair.clone(), kept, twin.clone(), Unit.clone());

    let tagged: Tagged<Vec<u8>> = Tagged { tag: PhantomData, span: 2..5, step: add_one, text: "ink".into(), boxed: "box".into(), shared: "rc".into() };
    let mut other = tagged.clone();
    other.text.push_str("well");
    other.span.start = 3;
    println!("{:?} {:?} {} {} {}", tagged.span, other.span, (other.step)(1), tagged.text, other.text);
    println!("{} {} {}", other.boxed, other.shared, Rc::strong_count(&tagged.shared));

    let cells = Rc::new(RefCell::new(vec![cast("z")]));
    let linked = Linked { strong: Rc::clone(&cells), weak: Rc::downgrade(&cells), count: Rc::new(Cell::new(1)), maybe: Some(Rc::new(cast("r"))) };
    {
        let second = linked.clone();
        second.strong.borrow_mut().push(cast("pushed"));
        second.count.set(second.count.get() + 1);
        println!("{} {} {}", Rc::strong_count(&cells), Rc::weak_count(&cells), Rc::strong_count(linked.maybe.as_ref().unwrap()));
        let all = vec![second.clone(), second];
        println!("{} {}", Rc::strong_count(&cells), all.len());
    }
    println!("{} {} {} {:?}", Rc::strong_count(&cells), Rc::weak_count(&cells), linked.count.get(), numbers(&cells.borrow()));
    println!("{:?}", linked.weak.upgrade().map(|c| c.borrow().len()));

    let crated = Crate { inside: Noisy("inside"), more: vec![Noisy("one"), Noisy("two")] };
    {
        let _second = crated.clone();
        println!("cloned");
    }
    println!("first goes");
    drop(crated);
    let stack = Stack { items: vec![cast("s")], clones: 0 };
    let stacks = vec![stack.clone(), stack];
    let deep = Some(stacks.clone());
    println!("{:?}", deep.map(|all| all.iter().map(|s| (s.clones, s.items[0].number)).collect::<Vec<_>>()));
}
