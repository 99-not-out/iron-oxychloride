// A program's own iterator that can be gone through from its end, that says
// how many items are left, and that is of an exact size.
use std::iter::FusedIterator;

/// The rungs of a ladder that nobody has stood on yet.
struct Rungs {
    lowest: u32,
    above: u32,
}

impl Iterator for Rungs {
    type Item = u32;
    fn next(&mut self) -> Option<u32> {
        if self.lowest == self.above {
            return None;
        }
        self.lowest += 1;
        Some(self.lowest - 1)
    }
    fn size_hint(&self) -> (usize, Option<usize>) {
        let left = (self.above - self.lowest) as usize;
        (left, Some(left))
    }
}

impl DoubleEndedIterator for Rungs {
    fn next_back(&mut self) -> Option<u32> {
        if self.lowest == self.above {
            return None;
        }
        self.above -= 1;
        Some(self.above)
    }
}

impl ExactSizeIterator for Rungs {}
impl FusedIterator for Rungs {}

/// Another iterator, the other way round.
struct Backwards<I>(I);

impl<I: DoubleEndedIterator> Iterator for Backwards<I> {
    type Item = I::Item;
    fn next(&mut self) -> Option<I::Item> {
        self.0.next_back()
    }
    fn size_hint(&self) -> (usize, Option<usize>) {
        self.0.size_hint()
    }
}

impl<I: DoubleEndedIterator> DoubleEndedIterator for Backwards<I> {
    fn next_back(&mut self) -> Option<I::Item> {
        self.0.next()
    }
}

impl<I: DoubleEndedIterator + ExactSizeIterator> ExactSizeIterator for Backwards<I> {
    fn len(&self) -> usize {
        self.0.len()
    }
}

/// How many there may be is all that this one says of itself.
struct AtMost(usize);

impl Iterator for AtMost {
    type Item = usize;
    fn next(&mut self) -> Option<usize> {
        self.0 = self.0.checked_sub(3)?;
        Some(self.0)
    }
    fn size_hint(&self) -> (usize, Option<usize>) {
        (0, Some(self.0))
    }
}

fn ends<I: DoubleEndedIterator>(mut it: I) -> (Option<I::Item>, Option<I::Item>) {
    (it.next(), it.next_back())
}

fn middle<I>(mut it: I) -> Option<I::Item>
where
    I: ExactSizeIterator,
{
    let half = it.len() / 2;
    it.nth(half)
}

fn main() {
    let mut rungs = Rungs {
        lowest: 1,
        above: 7,
    };
    println!("{:?} {:?} {}", rungs.next(), rungs.next_back(), rungs.len());
    println!("{:?}", rungs.size_hint());
    println!("{:?}", rungs.by_ref().rev().take(2).collect::<Vec<_>>());
    println!("{:?} {:?}", rungs.next(), rungs.next_back());
    println!("{:?} {}", rungs.next(), rungs.len());

    let ladder = || Rungs {
        lowest: 1,
        above: 7,
    };
    println!("{:?} {:?}", ends(ladder()), middle(ladder()));
    println!(
        "{:?}",
        ladder().rfold(String::new(), |text, n| text + &n.to_string())
    );
    println!(
        "{:?} {:?}",
        ladder().rfind(|n| n % 4 == 0),
        ladder().nth_back(1)
    );
    println!("{:?}", ladder().rposition(|n| n < 3));
    println!("{:?}", ladder().enumerate().rev().next());
    println!(
        "{:?}",
        ladder()
            .zip("abcdef".chars().collect::<Vec<_>>())
            .next_back()
    );
    println!("{}", ladder().map(|n| n * 2).skip(1).step_by(2).len());
    println!("{:?}", ladder().chain(20..22).rev().collect::<Vec<_>>());

    println!("{:?}", Backwards(ladder()).collect::<Vec<_>>());
    println!("{:?}", Backwards(Backwards(1..4)).rev().collect::<Vec<_>>());
    println!(
        "{} {}",
        Backwards(ladder()).len(),
        Backwards("hélas".chars()).rev().count()
    );
    println!("{:?}", ends(Backwards(["first", "second", "last"].iter())));

    println!(
        "{:?} {:?}",
        AtMost(10).size_hint(),
        AtMost(10).map(|n| n + 1).size_hint()
    );
    println!("{:?}", AtMost(10).chain(0..2).size_hint());
    println!("{:?}", AtMost(10).collect::<Vec<_>>());

    let both: Vec<Box<dyn DoubleEndedIterator<Item = u32>>> =
        vec![Box::new(ladder()), Box::new(vec![8, 9].into_iter())];
    for mut it in both {
        println!("{:?} {:?}", it.next_back(), it.next());
    }
    let mut lengths: Vec<Box<dyn ExactSizeIterator<Item = u32>>> = Vec::new();
    lengths.push(Box::new(ladder()));
    lengths.push(Box::new(0..2));
    println!("{}", lengths.iter().map(|it| it.len()).sum::<usize>());
}
