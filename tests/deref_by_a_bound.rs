// What a type parameter points at, where a bound says: `*x`, `x[i]` and a method of what
// is pointed at, under `T: Deref<Target = ..>`.
use std::ops::{Deref, DerefMut};
use std::rc::Rc;

fn star<T: Deref<Target = u8>>(x: T) -> u8 {
    *x + 1
}

fn first<T: Deref<Target = Vec<i32>>>(x: T) -> i32 {
    x[0] + x.len() as i32
}

fn total<T: Deref<Target = [u32]>>(x: T) -> u32 {
    x.iter().sum::<u32>() + x[x.len() - 1]
}

fn shout<T: Deref<Target = str>>(x: T) -> String {
    let text: &str = &*x;
    format!("{}{}", text.to_uppercase(), x.len())
}

fn bumped<T: DerefMut<Target = u32>>(mut x: T) -> u32 {
    *x += 1;
    *x *= 2;
    *x
}

fn pushed<T>(mut x: T) -> usize
where
    T: DerefMut<Target = Vec<char>>,
{
    x.push('z');
    x[0] = 'a';
    x.iter().filter(|c| **c == 'a').count() + x.len()
}

// the target is another parameter
fn copied<P, T>(p: P) -> (T, T)
where
    P: Deref<Target = T>,
    T: Copy,
{
    (*p, *p)
}

fn same<P: Deref>(a: P, b: P) -> bool
where
    P::Target: PartialEq,
{
    *a == *b
}

fn main() {
    println!("{} {} {}", star(Box::new(4u8)), star(&9u8), star(Rc::new(1u8)));
    println!("{} {}", first(&vec![6]), first(Box::new(vec![1, 2, 3])));
    println!("{} {}", total(vec![1u32, 2, 3]), total(&[5u32, 6][..]));
    println!("{} {}", shout(String::from("ahoy")), shout("aye"));
    let mut n = 4u32;
    println!("{} {}", bumped(&mut n), bumped(Box::new(1u32)));
    println!("{}", n);
    let mut chars = vec!['q', 'a'];
    println!("{} {:?}", pushed(&mut chars), chars);
    println!("{:?} {:?}", copied(&7i16), copied(Box::new('c')));
    println!("{} {}", same(&3, &3), same(Box::new("a"), Box::new("b")));
}
