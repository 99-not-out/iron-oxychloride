// `I::Item` is the `Item` of the trait that `I` is asked to have, wherever
// that is asked, and however many traits have an `Item`.

trait Shelf {
    type Item;
    fn first(&self) -> Self::Item;
}

struct Rack<I>(Vec<I>)
where
    I: Iterator + Clone,
    I::Item: Clone;

impl<I> Rack<I>
where
    I: Iterator + Clone,
    I::Item: Clone,
{
    fn across(&self) -> Vec<I::Item> {
        self.0.iter().flat_map(|row| row.clone()).collect()
    }
}

enum Load<I>
where
    I::Item: PartialEq,
    I: Iterator,
{
    Waiting(I),
    Weighed(Vec<I::Item>),
}

impl<I: Iterator> Load<I>
where
    I::Item: PartialEq,
{
    fn weigh(self) -> Load<I> {
        match self {
            Load::Waiting(items) => Load::Weighed(items.collect()),
            weighed => weighed,
        }
    }

    fn holds(&self, one: I::Item) -> bool {
        matches!(self, Load::Weighed(items) if items.contains(&one))
    }
}

struct Labelled<S, T>
where
    T: From<S::Item>,
    S: Shelf,
    S::Item: Clone,
{
    shelf: S,
    labels: Vec<T>,
    last: Option<S::Item>,
}

impl<S: Shelf, T: From<S::Item>> Labelled<S, T>
where
    S::Item: Clone,
{
    fn label(&mut self) -> usize {
        let item = self.shelf.first();
        self.last = Some(item.clone());
        self.labels.push(item.into());
        self.labels.len()
    }
}

struct Jars;

impl Shelf for Jars {
    type Item = u8;

    fn first(&self) -> u8 {
        3
    }
}

trait Take<I: Iterator> {
    fn take_all(&self, from: I) -> Vec<I::Item>;
    fn count_all(&self, from: I) -> usize {
        let all: Vec<I::Item> = from.collect();
        all.len()
    }
}

impl Take<std::ops::Range<i32>> for Jars {
    fn take_all(&self, from: std::ops::Range<i32>) -> Vec<i32> {
        from.rev().collect()
    }
}

impl<'a> Take<std::str::Chars<'a>> for Jars {
    fn take_all(&self, from: std::str::Chars<'a>) -> Vec<char> {
        from.collect()
    }
}

fn main() {
    println!("{:?}", Rack(vec![0..2, 5..7]).across());
    let load = Load::Waiting("ash".chars()).weigh();
    println!("{} {}", load.holds('s'), load.holds('k'));
    let mut jars: Labelled<Jars, u32> = Labelled {
        shelf: Jars,
        labels: vec![],
        last: None,
    };
    println!(
        "{} {} {:?} {:?}",
        jars.label(),
        jars.label(),
        jars.labels,
        jars.last
    );
    println!("{:?} {}", Jars.take_all(0..3), Jars.count_all(0..3));
    println!(
        "{:?} {}",
        Jars.take_all("oak".chars()),
        Jars.count_all("oak".chars())
    );
}
