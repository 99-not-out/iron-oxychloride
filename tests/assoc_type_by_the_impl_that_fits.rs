// A trait with two impls for a slice, told apart by what each asks of the
// elements: what a call gives is what the one that fits says it is, and in a
// function that is written for any it is not said until the types are known.

use std::borrow::Borrow;

trait Fuse<Item: ?Sized> {
    type Output;
    fn fuse(&self) -> Self::Output;
}

impl<S: Borrow<str>> Fuse<str> for [S] {
    type Output = String;
    fn fuse(&self) -> String {
        let mut out = String::new();
        for s in self {
            out.push_str(s.borrow());
        }
        out
    }
}

impl<T: Clone, V: Borrow<[T]>> Fuse<T> for [V] {
    type Output = Vec<T>;
    fn fuse(&self) -> Vec<T> {
        let mut out = Vec::new();
        for row in self {
            for x in row.borrow().iter() {
                out.push(x.clone());
            }
        }
        out
    }
}

fn fused<X, Item: ?Sized>(row: &[X]) -> <[X] as Fuse<Item>>::Output
where
    [X]: Fuse<Item>,
{
    row.fuse()
}

fn main() {
    println!("{}", ["a", "b"].fuse());
    println!("{:?}", [vec![1, 2], vec![3]].fuse());
    println!("{}", fused(&["a", "b"]).to_uppercase());
    println!("{:?}", fused(&[vec![1, 2], vec![3]]).iter().sum::<i32>());
}
