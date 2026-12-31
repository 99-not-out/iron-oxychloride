// `Self` in the declaration of the type that it is.
use std::collections::HashMap;
use std::rc::Rc;

#[derive(Debug, Clone, PartialEq)]
enum Sum {
    Number(i32),
    Bracket(Box<Self>),
    Both(Box<Self>, char, Box<Self>),
    Call { name: String, given: Vec<Self> },
}

impl Sum {
    fn value(&self) -> i32 {
        match self {
            Self::Number(n) => *n,
            Self::Bracket(inner) => inner.value(),
            Self::Both(a, '+', b) => a.value() + b.value(),
            Self::Both(a, _, b) => a.value() * b.value(),
            Self::Call { given, .. } => given.iter().map(Self::value).max().unwrap_or(0),
        }
    }
}

#[derive(Debug, Default)]
struct Tree<T> {
    leaf: Option<T>,
    left: Option<Box<Self>>,
    named: HashMap<String, Self>,
}

impl<T: Clone> Tree<T> {
    fn leaves(&self) -> Vec<T> {
        let mut all: Vec<T> = self.leaf.iter().cloned().collect();
        if let Some(left) = &self.left {
            all.extend(left.leaves());
        }
        for tree in self.named.values() {
            all.extend(tree.leaves());
        }
        all
    }
}

struct Stop {
    name: &'static str,
    next: Option<Rc<Self>>,
    onward: fn(&Self) -> usize,
}

fn stops(from: &Stop) -> usize {
    1 + from.next.as_ref().map_or(0, |next| (next.onward)(next))
}

fn main() {
    let sum = Sum::Both(
        Box::new(Sum::Bracket(Box::new(Sum::Number(3)))),
        '*',
        Box::new(Sum::Call {
            name: "max".into(),
            given: vec![Sum::Number(2), Sum::Number(7)],
        }),
    );
    println!("{} {:?}", sum.value(), sum);
    println!(
        "{}",
        Sum::Both(Box::new(sum.clone()), '+', Box::new(Sum::Number(1))).value()
    );
    let mut tree = Tree {
        leaf: Some('a'),
        ..Default::default()
    };
    tree.left = Some(Box::new(Tree {
        leaf: Some('b'),
        ..Default::default()
    }));
    tree.named.insert(
        "c".into(),
        Tree {
            leaf: Some('c'),
            ..Default::default()
        },
    );
    println!("{:?}", tree.leaves());
    let last = Rc::new(Stop {
        name: "Mull",
        next: None,
        onward: stops,
    });
    let first = Stop {
        name: "Oban",
        next: Some(last),
        onward: stops,
    };
    println!(
        "{} {} {}",
        first.name,
        first.next.as_ref().unwrap().name,
        (first.onward)(&first)
    );
}
