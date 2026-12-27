// An impl's own type parameter can have the name that the trait gave one of its own:
// `From<T>` calls its parameter `T`, and so does `impl<T> From<Vec<T>> for Stack<T>`.

use std::fmt::Debug;
use std::ops::{Add, Mul};

#[derive(Debug, Clone, PartialEq)]
struct Stack<T> {
    items: Vec<T>,
}

impl<T> From<Vec<T>> for Stack<T> {
    fn from(items: Vec<T>) -> Self {
        Stack { items }
    }
}

impl<T: Clone> From<&[T]> for Stack<T> {
    fn from(items: &[T]) -> Self {
        Stack { items: items.to_vec() }
    }
}

impl<T: Clone> From<[T; 2]> for Stack<Option<T>> {
    fn from(items: [T; 2]) -> Self {
        Stack { items: items.iter().cloned().map(Some).collect() }
    }
}

// the trait's `T` is what is made; the impl's is what is held
trait Convert<T> {
    fn convert(&self) -> T;

    // written by the trait, in the trait's own words
    fn twice(&self) -> (T, T) {
        (self.convert(), self.convert())
    }

    fn label(&self, of: &T) -> String
    where
        T: Debug,
    {
        format!("<{:?}>", of)
    }
}

impl<T: Clone> Convert<Vec<T>> for Stack<T> {
    fn convert(&self) -> Vec<T> {
        self.items.clone()
    }
}

impl<T: Clone> Convert<Option<T>> for Stack<T> {
    fn convert(&self) -> Option<T> {
        self.items.last().cloned()
    }

    fn label(&self, of: &Option<T>) -> String
    where
        Option<T>: Debug,
    {
        format!("top {:?} of {}", of, self.items.len())
    }
}

trait Holder<T> {
    type Inner;
    const DEPTH: usize;
    fn inner(&self) -> Self::Inner;
    fn held(&self) -> T;
    fn depth(&self) -> usize {
        Self::DEPTH
    }
}

impl<T: Copy + Default> Holder<(T, T)> for Stack<T> {
    type Inner = Vec<(usize, T)>;
    const DEPTH: usize = 2;

    fn inner(&self) -> Vec<(usize, T)> {
        self.items.iter().copied().enumerate().collect()
    }

    fn held(&self) -> (T, T) {
        let first = self.items.first().copied().unwrap_or_default();
        (first, self.items.last().copied().unwrap_or(first))
    }
}

// `Rhs` is the name that the library's operator traits use
impl<Rhs: Copy, T: Copy + Mul<Rhs, Output = T>> Mul<Rhs> for Stack<T> {
    type Output = Stack<T>;
    fn mul(self, by: Rhs) -> Stack<T> {
        Stack { items: self.items.iter().map(|&item| item * by).collect() }
    }
}

impl<T: Copy + Add<Output = T>> Add<Stack<T>> for Stack<T> {
    type Output = Vec<T>;
    fn add(self, other: Stack<T>) -> Vec<T> {
        self.items.iter().zip(&other.items).map(|(&a, &b)| a + b).collect()
    }
}

fn main() {
    let numbers = Stack::from(vec![3, 1, 4]);
    let words: Stack<String> = Stack::from(&["a".to_string(), "b".to_string()][..]);
    let maybe = Stack::from(['x', 'y']);
    let also: Stack<u8> = vec![7u8, 8].into();
    println!("{:?} {:?} {:?} {:?}", numbers, words, maybe, also);

    let all: Vec<i32> = numbers.convert();
    let top: Option<i32> = numbers.convert();
    println!("{:?} {:?}", all, top);
    let both: (Vec<String>, Vec<String>) = words.twice();
    let tops: (Option<String>, Option<String>) = words.twice();
    println!("{:?} {:?}", both, tops);
    println!("{} {}", numbers.label(&vec![9]), numbers.label(&Some(5)));

    println!("{:?} {:?} {} {}", numbers.inner(), numbers.held(), numbers.depth(), <Stack<i32> as Holder<(i32, i32)>>::DEPTH);
    let empty: Stack<f64> = Stack::from(Vec::new());
    println!("{:?} {:?}", empty.held(), empty.inner());

    println!("{:?} {:?}", numbers.clone() * 10, Stack::from(vec![1.5, 2.0]) * 2.0);
    println!("{:?}", numbers.clone() + Stack::from(vec![10, 20, 30]));
}
