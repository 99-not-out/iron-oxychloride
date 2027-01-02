// Numbers that are types. One impl asks the same trait of a larger type than
// its own, which has to come to an end: there is one that asks nothing.
use std::marker::PhantomData;
use std::ops::{Shl, Sub};

struct Nought;
struct One;
struct Next<N>(PhantomData<N>);

impl<N> Next<N> {
    fn new() -> Self {
        Next(PhantomData)
    }
}

trait Count {
    const COUNT: u32;
    fn count(&self) -> u32 {
        Self::COUNT
    }
}

impl Count for Nought {
    const COUNT: u32 = 0;
}

impl<N: Count> Count for Next<N> {
    const COUNT: u32 = N::COUNT + 1;
}

impl Sub<One> for Next<Nought> {
    type Output = Nought;
    fn sub(self, _: One) -> Nought {
        Nought
    }
}

impl<N> Sub<One> for Next<Next<N>> {
    type Output = Next<N>;
    fn sub(self, _: One) -> Next<N> {
        Next::new()
    }
}

type Less<A> = <A as Sub<One>>::Output;
type Moved<A, By> = <A as Shl<By>>::Output;

impl<N> Shl<Nought> for Next<N> {
    type Output = Next<N>;
    fn shl(self, _: Nought) -> Next<N> {
        self
    }
}

impl<N, By> Shl<Next<By>> for Next<N>
where
    Next<By>: Sub<One>,
    Next<Next<N>>: Shl<Less<Next<By>>>,
{
    type Output = Moved<Next<Next<N>>, Less<Next<By>>>;
    fn shl(self, by: Next<By>) -> Self::Output {
        Next::<Next<N>>::new().shl(by - One)
    }
}

trait Plus<Other> {
    type Sum;
}

impl<Other> Plus<Other> for Nought {
    type Sum = Other;
}

impl<N: Plus<Other>, Other> Plus<Other> for Next<N> {
    type Sum = Next<N::Sum>;
}

type Two = Next<Next<Nought>>;
type Five = <Two as Plus<Next<Two>>>::Sum;

fn main() {
    println!("{} {}", Two::new().count(), (Two::new() - One).count());
    println!("{} {}", Five::COUNT, <Five as Plus<Five>>::Sum::COUNT);
}
