// A pair of something lent and something owned, put through what the library
// does with values: only the owned half is ever dropped.

use std::cell::Cell;
use std::collections::HashMap;
use std::rc::Rc;

struct Float<'a>(&'static str, &'a Cell<u32>);

impl Drop for Float<'_> {
    fn drop(&mut self) {
        self.1.set(self.1.get() + 1);
        println!("    ({} sinks)", self.0);
    }
}

struct Net<'a> {
    marker: &'a Float<'a>,
    floats: Vec<(&'a Float<'a>, Rc<String>)>,
    spare: Option<(&'a Float<'a>, Float<'a>)>,
}

fn cast<'a>(marker: &'a Float<'a>, line: &Rc<String>) -> (&'a Float<'a>, Rc<String>) {
    (marker, Rc::clone(line))
}

fn main() {
    let sunk = Cell::new(0);
    let line = Rc::new(String::from("line"));
    let cork = Float("cork", &sunk);
    let glass = Float("glass", &sunk);
    let show = |what: &str| println!("  {}: {} sunk, {} on the line", what, sunk.get(), Rc::strong_count(&line));

    cast(&cork, &line);
    show("a pair nobody takes");
    let n = cast(&cork, &line).1.len();
    show("a pair used in passing");
    if cast(&glass, &line).0 .0 == "glass" {
        show("a pair in a condition");
    }
    show("after it");

    let mut stack = vec![cast(&cork, &line), cast(&glass, &line), cast(&cork, &line)];
    show("three in a vector");
    while let Some((float, held)) = stack.pop() {
        if float.0 == "glass" {
            drop(held);
            break;
        }
    }
    show("popped two");
    stack.push(cast(&glass, &line));
    stack.insert(0, cast(&glass, &line));
    let removed = stack.remove(1);
    show("pushed two, removed one");
    drop(removed);
    stack[0] = cast(&cork, &line);
    show("one replaced");
    let tail = stack.split_off(1);
    show("split");
    stack.extend(tail);
    stack.swap_remove(0);
    show("joined, one swapped out");
    for (float, held) in stack.drain(..) {
        println!("    drained {} {}", float.0, held.len());
    }
    show("drained");

    let mut net = Net { marker: &cork, floats: vec![cast(&glass, &line)], spare: None };
    net.spare = Some((&glass, Float("lead", &sunk)));
    show("a net");
    net.spare = Some((&cork, Float("tin", &sunk)));
    show("a new spare");
    if let Some((lent, own)) = net.spare.take() {
        println!("    took {} and {}", lent.0, own.0);
    }
    show("spare taken");
    net.floats = Vec::new();
    show("floats replaced");
    net.marker = &glass;
    let Net { marker, floats, spare } = net;
    println!("    {} {} {}", marker.0, floats.len(), spare.is_none());

    let mut by_name: HashMap<&str, (&Float, Rc<String>)> = HashMap::new();
    by_name.insert("a", cast(&cork, &line));
    by_name.insert("a", cast(&glass, &line));
    show("one put over another");
    let old = by_name.insert("a", cast(&cork, &line));
    show("the old one kept");
    drop(old);
    by_name.entry("a").or_insert(cast(&glass, &line));
    by_name.entry("b").or_insert_with(|| cast(&glass, &line));
    show("entries");
    by_name.remove("a");
    show("one removed");
    by_name.retain(|_, pair| pair.0 .0 == "cork");
    show("none retained");

    let mut slot = Some(cast(&cork, &line));
    slot = slot.filter(|pair| pair.0 .0 == "glass");
    show("filtered away");
    slot.get_or_insert(cast(&glass, &line));
    let was = slot.replace(cast(&cork, &line));
    show("replaced");
    let both = was.zip(slot);
    show("zipped");
    let lengths = both.map(|(a, b)| a.1.len() + b.1.len()).unwrap_or(0);
    show("mapped");

    let keep = cast(&cork, &line);
    let once = move || keep.1.len() + keep.0 .0.len();
    show("taken by a closure");
    println!("    {} {} {}", once(), n, lengths);
    drop(once);
    show("the closure is gone");
    let value = 'found: {
        for round in 0..3 {
            let pair = cast(&glass, &line);
            if round == 1 {
                break 'found pair;
            }
        }
        cast(&cork, &line)
    };
    show("out of a labelled block");
    drop(value);
    show("done");
}
