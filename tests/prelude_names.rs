// What a program may name with no `use`: every name of the prelude of the
// 2021 edition, each made use of once.

struct Sack {
    stones: Vec<u32>,
}

impl Drop for Sack {
    fn drop(&mut self) {
        println!("a sack of {} is emptied", self.stones.len());
    }
}

#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Default, Debug)]
struct Weight(u32);

impl From<u32> for Weight {
    fn from(grams: u32) -> Weight {
        Weight(grams)
    }
}

impl TryFrom<i64> for Weight {
    type Error = String;
    fn try_from(grams: i64) -> Result<Weight, String> {
        if grams < 0 {
            Err(String::from("less than nothing"))
        } else {
            Ok(Weight(grams as u32))
        }
    }
}

impl AsRef<u32> for Weight {
    fn as_ref(&self) -> &u32 {
        &self.0
    }
}

impl AsMut<u32> for Weight {
    fn as_mut(&mut self) -> &mut u32 {
        &mut self.0
    }
}

struct Scale(Vec<Weight>);

impl FromIterator<Weight> for Scale {
    fn from_iter<I: IntoIterator<Item = Weight>>(weights: I) -> Scale {
        Scale(weights.into_iter().collect())
    }
}

impl Extend<Weight> for Scale {
    fn extend<I: IntoIterator<Item = Weight>>(&mut self, weights: I) {
        for weight in weights {
            self.0.push(weight);
        }
    }
}

struct Halving(u32);

impl Iterator for Halving {
    type Item = u32;
    fn next(&mut self) -> Option<u32> {
        if self.0 == 0 {
            None
        } else {
            self.0 /= 2;
            Some(self.0)
        }
    }
}

fn heaviest<T: Ord + Copy + Sized>(weights: &[T]) -> Option<T> {
    weights.iter().copied().max()
}

fn same<T: PartialEq + ?Sized>(left: &T, right: &T) -> bool {
    left == right
}

fn ordered<T: PartialOrd>(left: T, right: T) -> bool {
    left < right
}

fn alike<T: Eq>(left: T, right: T) -> bool {
    left == right
}

fn carried<T: Send + Sync + Unpin>(load: T) -> T {
    load
}

fn once(work: impl FnOnce() -> u32) -> u32 {
    work()
}

fn again(mut work: impl FnMut() -> u32) -> u32 {
    work() + work()
}

fn asked(work: &dyn Fn(u32) -> u32) -> u32 {
    work(4)
}

fn ends<I: DoubleEndedIterator<Item = u32>>(mut row: I) -> (Option<u32>, Option<u32>) {
    (row.next(), row.next_back())
}

fn counted<I: ExactSizeIterator>(row: I) -> usize {
    row.len()
}

fn weighed<W: Into<Weight>>(grams: W) -> Weight {
    grams.into()
}

fn tried<W: TryInto<Weight>>(grams: W) -> bool {
    grams.try_into().is_ok()
}

fn written<S: ToString>(shown: S) -> String {
    shown.to_string()
}

fn owned<B: ToOwned + ?Sized>(lent: &B) -> B::Owned {
    lent.to_owned()
}

fn empty<T: Default>() -> T {
    T::default()
}

fn main() {
    let sack = Sack { stones: vec![3, 1, 2] };
    let boxed: Box<u32> = Box::new(7);
    let named: String = String::new();
    let some: Option<u32> = Some(*boxed);
    let none: Option<u32> = None;
    let fine: Result<u32, String> = Ok(1);
    let poor: Result<u32, String> = Err(named.clone());
    println!("{some:?} {none:?} {fine:?} {poor:?}");

    let weights = [Weight(4), Weight(9), Weight(2)];
    println!("{:?}", heaviest(&weights));
    println!("{} {}", same("oak", "oak"), same(&weights[0], &weights[1]));
    println!("{} {}", ordered(Weight(1), Weight(2)), alike(Weight(3), Weight(3)));
    println!("{:?}", carried(weights[1].clone()));

    let mut turns = 0;
    println!("{} {} {}", once(|| 5), again(|| { turns += 1; turns }), asked(&|n| n * 3));
    println!("{:?} {}", ends(vec![1, 2, 3].into_iter()), counted([1, 2].iter()));
    println!("{:?} {} {}", weighed(12u32), tried(-3i64), tried(3i64));
    println!("{} {}", written(4.5), owned("elm"));
    println!("{:?} {:?}", empty::<Weight>(), empty::<String>());

    let mut scale: Scale = weights.iter().copied().collect();
    scale.extend([Weight(1)]);
    let mut heaviest_yet = Weight::default();
    for weight in &scale.0 {
        if *weight.as_ref() > *heaviest_yet.as_ref() {
            *heaviest_yet.as_mut() = weight.0;
        }
    }
    println!("{} {:?}", scale.0.len(), heaviest_yet);
    println!("{:?}", Halving(20).collect::<Vec<u32>>());
    println!("{:?}", Vec::<u32>::from_iter(Halving(5)));

    println!("{} {}", size_of::<u8>(), size_of_val(&0u32));
    println!("{} {}", align_of::<u8>(), align_of_val(&0u8));
    drop(sack);
    println!("done");
}
