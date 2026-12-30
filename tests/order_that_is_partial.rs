// An order that leaves some pairs out: a `partial_cmp` of the program's that
// gives None for two values, wherever such values are held. `<` and the other
// three are false of a pair that has no order, and so is every one of them
// for a tuple, a row, an Option or a derived struct that comes to such a pair
// before anything settles it.

use std::cmp::Ordering;
use std::rc::Rc;

// A stretch of the shore between two marks. One stretch is before another
// only when it ends before the other begins; two that overlap have no order.
#[derive(Debug, Clone, Copy, PartialEq)]
struct Stretch {
    from: u32,
    to: u32,
}

impl PartialOrd for Stretch {
    fn partial_cmp(&self, other: &Stretch) -> Option<Ordering> {
        if self == other {
            Some(Ordering::Equal)
        } else if self.to <= other.from {
            Some(Ordering::Less)
        } else if other.to <= self.from {
            Some(Ordering::Greater)
        } else {
            None
        }
    }
}

fn stretch(from: u32, to: u32) -> Stretch {
    Stretch { from, to }
}

#[derive(Debug, PartialEq, PartialOrd)]
struct Survey {
    year: u16,
    shore: Stretch,
    depth: f32,
}

#[derive(Debug, PartialEq, PartialOrd)]
enum Claim {
    Open,
    Staked(Stretch),
    Shared(Stretch, Stretch),
}

fn first_before<T: PartialOrd>(row: &[T]) -> Option<usize> {
    row.windows(2).position(|pair| pair[0] < pair[1])
}

fn main() {
    let (near, far, wide) = (stretch(0, 4), stretch(6, 9), stretch(2, 7));
    println!("{:?} {:?} {:?}", near.partial_cmp(&far), far.partial_cmp(&near), near.partial_cmp(&wide));
    println!("{} {} {} {}", near < far, near <= wide, wide >= wide, far > wide);
    println!("{:?} {:?}", (near, 1).partial_cmp(&(wide, 0)), (1, near).partial_cmp(&(0, wide)));
    println!("{} {} {}", (near, 1) < (far, 0), (near, 1) <= (near, 1), (wide, 1) > (near, 0));
    println!("{:?} {:?}", vec![near, far].partial_cmp(&vec![near, wide]), vec![near].partial_cmp(&vec![near, wide]));
    println!("{} {}", [near, wide] < [near, far], [far] > [near]);
    println!("{:?} {:?} {}", Some(near).partial_cmp(&Some(wide)), Some(near).partial_cmp(&None), Some(near) < Some(far));
    println!("{:?} {}", Rc::new(near).partial_cmp(&Rc::new(far)), Box::new(wide) < Box::new(far));
    let old = Survey { year: 1802, shore: near, depth: 3.5 };
    println!(
        "{:?} {:?} {:?}",
        old.partial_cmp(&Survey { year: 1802, shore: far, depth: 0.0 }),
        old.partial_cmp(&Survey { year: 1802, shore: wide, depth: 0.0 }),
        old.partial_cmp(&Survey { year: 1802, shore: near, depth: f32::NAN })
    );
    println!("{} {}", old < Survey { year: 1803, shore: wide, depth: f32::NAN }, old >= Survey { year: 1802, shore: wide, depth: 1.0 });
    println!(
        "{:?} {:?} {:?}",
        Claim::Staked(near).partial_cmp(&Claim::Staked(wide)),
        Claim::Open.partial_cmp(&Claim::Staked(wide)),
        Claim::Shared(near, far).partial_cmp(&Claim::Shared(near, wide))
    );
    println!("{} {}", Claim::Staked(far) > Claim::Staked(near), Claim::Shared(near, far) <= Claim::Shared(near, wide));
    let row = [far, wide, near, far];
    println!("{:?} {:?}", first_before(&row), first_before(&[(wide, 1), (near, 2)]));
    println!("{:?} {:?}", row.iter().partial_cmp([far, far].iter()), row.iter().partial_cmp([far, near].iter()));
    println!("{} {} {}", row.iter().lt([far, far].iter()), row.iter().ge(row.iter()), [near].iter().le([wide].iter()));
    println!("{:?}", row.iter().copied().fold(None, |best: Option<Stretch>, s| match best {
        Some(b) if b.partial_cmp(&s) != Some(Ordering::Less) => Some(b),
        _ => Some(s),
    }));
    let mut sorted = vec![far, near, stretch(4, 6)];
    sorted.sort_by(|a, b| a.partial_cmp(b).unwrap());
    println!("{:?}", sorted);
    println!("{:?}", sorted.iter().max_by(|a, b| a.partial_cmp(b).unwrap()));
    println!("{:?}", sorted.iter().min_by(|a, b| a.partial_cmp(b).unwrap_or(Ordering::Equal)));
}
