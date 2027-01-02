// What a `#[derive]` asks of a struct that holds a `G::Output`: that this can
// be cloned, shown or compared, as well as that G can. Where it cannot, the
// struct is there all the same, and only what was derived is not.

use std::collections::HashSet;
use std::fmt::Debug;
use std::hash::Hash;

trait Gen {
    type Output;
    type Seed: Default;
    fn made(&mut self) -> Self::Output;
}

#[derive(Clone, Debug, PartialEq, Eq, Hash, PartialOrd, Ord, Default)]
struct Steps(u8);

impl Gen for Steps {
    type Output = [u8; 2];
    type Seed = u8;
    fn made(&mut self) -> [u8; 2] {
        self.0 += 2;
        [self.0 - 1, self.0]
    }
}

struct Opaque;

#[derive(Clone)]
struct Silent;

impl Gen for Silent {
    type Output = Opaque;
    type Seed = ();
    fn made(&mut self) -> Opaque {
        Opaque
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Hash, PartialOrd, Ord)]
struct Block<G: Gen> {
    results: G::Output,
    earlier: Vec<G::Output>,
    core: G,
}

impl<G: Gen> Block<G> {
    fn new(mut core: G) -> Self {
        let results = core.made();
        let earlier = vec![core.made()];
        Block {
            results,
            earlier,
            core,
        }
    }
}

#[derive(Debug, Clone, Default, PartialEq)]
enum Held<G: Gen> {
    One(G::Output),
    Two {
        a: G::Output,
        b: Option<Box<G::Output>>,
    },
    #[default]
    None,
}

#[derive(Clone, Copy, Debug)]
struct Pair<I: Iterator> {
    last: Option<I::Item>,
    from: I,
}

#[derive(Clone, Copy, Debug, PartialEq)]
struct Flat<G>(G, G::Output)
where
    G: Gen;

#[derive(Clone, Copy, Debug, PartialEq)]
struct Small;

impl Gen for Small {
    type Output = u32;
    type Seed = u8;
    fn made(&mut self) -> u32 {
        7
    }
}

fn again<G: Gen + Clone>(block: &Block<G>) -> Block<G>
where
    G::Output: Clone,
{
    block.clone()
}

fn shown<T: Debug>(what: &T) -> String {
    format!("{what:?}")
}

fn distinct<T: Hash + Eq>(all: Vec<T>) -> usize {
    all.into_iter().collect::<HashSet<_>>().len()
}

fn main() {
    let block = Block::new(Steps(0));
    let other = again(&block);
    println!("{} {}", shown(&block), block == other);
    println!("{:?}", Block::new(Steps(4)).cmp(&block));
    println!("{}", distinct(vec![block, other, Block::new(Steps(2))]));

    // (what cannot be cloned or shown is held all the same)
    let silent = Block::new(Silent);
    println!(
        "{} {}",
        silent.earlier.len(),
        matches!(silent.results, Opaque)
    );
    let _ = silent.core.clone();

    let two: Held<Steps> = Held::Two {
        a: [1, 2],
        b: Some(Box::new([3, 4])),
    };
    println!("{:?} {}", two.clone(), two == Held::One([1, 2]));
    println!("{:?}", Held::<Steps>::default());
    let _unseen: Held<Silent> = Held::One(Opaque);
    // (the default of an enum asks nothing of what its other variants hold)
    println!("{}", matches!(Held::<Silent>::default(), Held::None));

    let flat = Flat(Small, 5);
    let copied = flat;
    println!("{flat:?} {}", flat == copied);
    let pair = Pair {
        last: Some('a'),
        from: "bc".chars(),
    };
    println!("{:?}", pair.clone().from.next().or(pair.last));
}
