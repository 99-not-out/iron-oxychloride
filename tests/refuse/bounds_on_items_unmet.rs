// What is asked of an associated type where its trait is named is asked of
// whatever it is: and there is nothing of the kind to ask of an object, whose
// types have to be said.

use std::fmt::Display;

struct Silent;

fn listed(things: impl Iterator<Item: Display>) -> usize {
    things.count()
}

fn largest<I: IntoIterator<Item: Ord>>(things: I) -> usize {
    things.into_iter().count()
}

trait Names: Iterator<Item: Display> {}

struct Quiet;

impl Iterator for Quiet {
    type Item = Silent;

    fn next(&mut self) -> Option<Silent> {
        None
    }
}

impl Names for Quiet {}

fn main() {
    listed([Silent].into_iter());
    largest([1.5]);
}
