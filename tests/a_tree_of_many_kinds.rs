//! A tree whose kinds of node hold one another every way round, as the kinds
//! of a language's syntax tree do. None of them borrows anything and none has
//! a `drop`, and the compiler has to find that out without going every way
//! there is from one kind to another: of those there are hundreds of millions.

#![allow(non_snake_case)]

use std::rc::Rc;

/// Declares each of the kinds, with a place in it for each of them.
macro_rules! kinds {
    ($($kind:ident)*) => { kinds!(@each [$($kind)*] $($kind)*); };
    (@each $all:tt $($kind:ident)*) => { $(kinds!(@one $kind $all);)* };
    (@one $kind:ident [$($all:ident)*]) => {
        #[derive(Default)]
        struct $kind {
            size: usize,
            $($all: Option<Box<$all>>,)*
        }
    };
}

kinds!(Arm Block Bound Call Clause Closure Expr Field Item Pattern Step Type Value);

/// One that does borrow, over kinds that do not, and one that is dropped.
struct Noted<'a> {
    of: &'a Expr,
    beside: Item,
    seen: Rc<Block>,
}

fn larger<'a>(one: &'a Expr, other: &'a Expr) -> &'a Expr {
    if one.size < other.size {
        other
    } else {
        one
    }
}

fn of_size(size: usize) -> Expr {
    Expr {
        size,
        ..Default::default()
    }
}

fn main() {
    let mut call = of_size(4);
    call.Call = Some(Box::new(Call {
        size: 3,
        Type: Some(Box::new(Type::default())),
        ..Default::default()
    }));
    let end = of_size(1);
    let kept = larger(&end, &call);
    println!(
        "{} {}",
        kept.size,
        kept.Call.as_ref().map_or(0, |call| call.size)
    );

    let seen = Rc::new(Block::default());
    let note = Noted {
        of: kept,
        beside: Item::default(),
        seen: Rc::clone(&seen),
    };
    println!("{} {}", note.of.size, note.beside.size + note.seen.size);
    println!("{}", Rc::strong_count(&seen));
    drop(note);
    println!("{}", Rc::strong_count(&seen));
}
