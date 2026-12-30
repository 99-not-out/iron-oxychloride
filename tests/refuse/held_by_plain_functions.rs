// What a function of std::mem, std::iter or std::hint is given goes where its
// signature says: into the other place, or into what comes back.

use std::hint::black_box;
use std::iter;
use std::mem::{self, size_of};

fn put_in_its_place() {
    let mut shown = "ebb";
    {
        let text = String::from("flow");
        mem::replace(&mut shown, &text);
    }
    println!("{}", shown);
}

fn changed_places() {
    let mut shown = "ebb";
    {
        let text = String::from("flow");
        let mut other = &text[..];
        mem::swap(&mut shown, &mut other);
    }
    println!("{}", shown);
}

fn given_once() {
    let one;
    {
        let text = String::from("flow");
        one = iter::once(&text);
    }
    println!("{}", one.count());
}

fn given_again_and_again() {
    let many;
    {
        let text = String::from("flow");
        many = iter::repeat(&text[..]);
    }
    println!("{:?}", many.take(2).collect::<String>());
}

fn made_with_what_is_lent() {
    let mut turns = 0;
    let made = iter::from_fn(|| {
        turns += 1;
        Some(turns)
    });
    println!("{}", turns);
    println!("{}", made.take(2).sum::<i32>());
}

fn started_from() {
    let chain;
    {
        let depths = vec![1, 2];
        chain = iter::successors(Some(&depths[0]), |_| None);
    }
    println!("{}", chain.count());
}

fn side_by_side() {
    let pairs;
    {
        let depths = vec![1, 2];
        pairs = iter::zip(&depths, 0..);
    }
    println!("{}", pairs.count());
}

fn as_it_was() {
    let same;
    {
        let text = String::from("flow");
        same = black_box(&text);
    }
    println!("{}", same);
}

fn of_what() {
    let size = size_of();
    println!("{}", size);
}

fn main() {}
