//! A trait of our own with `Iterator` above it, and enums that are objects of
//! it: in a box, or lent from where they are.

trait Steps: Iterator<Item = u32> {
    fn left(&self) -> u32;
}

#[derive(Debug)]
enum Way<I> {
    Over,
    Along(I, u32),
}

impl<I: Iterator<Item = u32>> Iterator for Way<I> {
    type Item = u32;

    fn next(&mut self) -> Option<u32> {
        let step = match self {
            Way::Along(steps, left) if *left > 0 => {
                *left -= 1;
                steps.next()
            }
            _ => None,
        };
        if step.is_none() {
            *self = Way::Over;
        }
        step
    }

    fn size_hint(&self) -> (usize, Option<usize>) {
        (0, Some(self.left() as usize))
    }
}

impl<I: Iterator<Item = u32>> Steps for Way<I> {
    fn left(&self) -> u32 {
        match self {
            Way::Over => 0,
            Way::Along(_, left) => *left,
        }
    }
}

struct Walk {
    way: Way<std::ops::RangeFrom<u32>>,
    name: &'static str,
}

/// The first one counts a hundredfold, and two more as they are.
fn weighed(steps: &mut dyn Steps) -> u32 {
    let first = steps.next().unwrap_or(0);
    first * 100 + steps.take(2).sum::<u32>()
}

fn rest(steps: &mut dyn Steps) -> Vec<u32> {
    steps.collect()
}

fn main() {
    let mut way = Way::Along(1..9, 5);
    println!("{} {}", weighed(&mut way), way.left());
    println!("{:?}", (&mut way as &mut dyn Steps).size_hint());
    println!("{:?} {way:?}", rest(&mut way));
    println!("{} {way:?}", weighed(&mut way));

    let mut walk = Walk {
        way: Way::Along(20.., 6),
        name: "ridge",
    };
    {
        let steps: &mut dyn Steps = &mut walk.way;
        println!("{:?} {}", steps.next(), steps.left());
    }
    println!(
        "{} {:?} {}",
        walk.name,
        rest(&mut walk.way),
        walk.way.left()
    );

    let mut all: Vec<Box<dyn Steps>> = vec![
        Box::new(Way::<std::vec::IntoIter<u32>>::Over),
        Box::new(Way::Along(vec![5, 6, 7].into_iter(), 2)),
        Box::new(Way::Along([1, 2, 3, 4].into_iter().rev(), 9)),
    ];
    for steps in all.iter_mut() {
        println!("{:?} {}", steps.next(), steps.left());
    }
    for (i, steps) in all.into_iter().enumerate() {
        println!("{i} {:?}", steps.zip(10..).collect::<Vec<_>>());
    }
}
