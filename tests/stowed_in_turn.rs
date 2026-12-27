// `IntoIterator` for a generic type of the program's and for a reference to
// it, and as a bound: on a type parameter, on what a parameter is gone
// through to, and on a reference to a parameter.
use std::collections::HashMap;

struct Stack<T> {
    items: Vec<T>,
}

impl<T> IntoIterator for Stack<T> {
    type Item = T;
    type IntoIter = std::iter::Rev<std::vec::IntoIter<T>>;

    fn into_iter(self) -> Self::IntoIter {
        self.items.into_iter().rev()
    }
}

impl<'a, T> IntoIterator for &'a Stack<T> {
    type Item = &'a T;
    type IntoIter = std::iter::Rev<std::slice::Iter<'a, T>>;

    fn into_iter(self) -> Self::IntoIter {
        self.items.iter().rev()
    }
}

fn shared<'a, 'b, A, B, E>(left: &'a A, right: &'b B) -> usize
where
    &'a A: IntoIterator<Item = E>,
    &'b B: IntoIterator<Item = E>,
    E: PartialEq,
{
    let mut count = 0;
    for l in left.into_iter() {
        for r in right.into_iter() {
            if l == r {
                count += 1;
            }
        }
    }
    count
}

fn widest<C>(things: C) -> usize
where
    C: IntoIterator,
    C::Item: AsRef<str>,
{
    things.into_iter().map(|thing| thing.as_ref().len()).max().unwrap_or(0)
}

fn total<'a, C>(things: &'a C) -> u32
where
    &'a C: IntoIterator<Item = &'a u32>,
{
    let mut sum = 0;
    for thing in things {
        sum += *thing;
    }
    sum
}

fn main() {
    let stack = Stack { items: vec![1u32, 2, 3] };
    for item in &stack {
        print!("{item} ");
    }
    println!();
    println!("{}", total(&stack));
    println!("{}", total(&vec![4u32, 5]));
    println!("{}", total(&[6u32, 7, 8]));
    println!("{}", shared(&stack, &[3u32, 1, 9]));
    println!("{}", shared(&vec![1, 2, 2], &[2, 5]));
    let mut ages = HashMap::new();
    ages.insert("keel", 3);
    let more = HashMap::from([("keel", 3), ("mast", 1)]);
    println!("{}", shared(&ages, &more));
    println!("{}", widest(vec!["jib", "spinnaker"]));
    println!("{}", widest(&["genoa".to_string()]));
    let doubled: Vec<u32> = stack.into_iter().map(|item| item * 2).collect();
    println!("{doubled:?}");
    let words = Stack { items: vec![String::from("aft"), String::from("abeam")] };
    let lengths: Vec<usize> = (&words).into_iter().map(|word| word.len()).collect();
    println!("{lengths:?}");
    for word in words {
        print!("{word} ");
    }
    println!();
}
