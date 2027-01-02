// A method of a trait has type parameters of its own, and an impl may have
// parameters by the same letters: the `B` of the one is not the `B` of the
// other, whether the impl writes the method or the trait provides it.

use std::fmt::Debug;

trait Feed {
    type Item;
    type Error;

    fn next(&mut self) -> Result<Option<Self::Item>, Self::Error>;

    fn fold_all<B, E, F>(&mut self, first: B, mut f: F) -> Result<B, E>
    where
        Self: Sized,
        E: From<Self::Error>,
        F: FnMut(B, Self::Item) -> Result<B, E>,
    {
        let mut so_far = first;
        while let Some(item) = self.next()? {
            so_far = f(so_far, item)?;
        }
        Ok(so_far)
    }

    fn with_each<B: Clone>(&mut self, mark: B) -> Result<Vec<(B, Self::Item)>, Self::Error>
    where
        Self: Sized,
    {
        let mut all = Vec::new();
        while let Some(item) = self.next()? {
            all.push((mark.clone(), item));
        }
        Ok(all)
    }

    fn mapped<B, F: FnMut(Self::Item) -> Result<B, Self::Error>>(self, f: F) -> Mapped<Self, F>
    where
        Self: Sized,
    {
        Mapped { feed: self, f }
    }
}

struct Count(u8, u8);

impl Feed for Count {
    type Item = u8;
    type Error = String;
    fn next(&mut self) -> Result<Option<u8>, String> {
        self.0 += 1;
        match self.0 {
            n if n > self.1 => Ok(None),
            9 => Err("nine".to_string()),
            n => Ok(Some(n)),
        }
    }
}

// the impl's B is what the closure gives; that of `fold_all` is another
struct Mapped<T, F> {
    feed: T,
    f: F,
}

impl<T: Feed, F: FnMut(T::Item) -> Result<B, T::Error>, B> Feed for Mapped<T, F> {
    type Item = B;
    type Error = T::Error;

    fn next(&mut self) -> Result<Option<B>, T::Error> {
        match self.feed.next()? {
            Some(item) => Ok(Some((self.f)(item)?)),
            None => Ok(None),
        }
    }

    fn fold_all<C, E, G>(&mut self, first: C, mut g: G) -> Result<C, E>
    where
        E: From<T::Error>,
        G: FnMut(C, B) -> Result<C, E>,
    {
        let f = &mut self.f;
        self.feed
            .fold_all(first, |so_far, item| g(so_far, f(item)?))
    }
}

// the items are the impl's B, and nothing but `next` is written
struct Kept<T, B> {
    label: T,
    items: Vec<B>,
}

impl<T: Clone, B> Feed for Kept<T, B> {
    type Item = (T, B);
    type Error = ();
    fn next(&mut self) -> Result<Option<(T, B)>, ()> {
        Ok(self.items.pop().map(|item| (self.label.clone(), item)))
    }
}

// called where there is a third B
fn lengths<T: Clone + Debug, B: Debug>(kept: &mut Kept<T, B>) -> Result<usize, ()> {
    kept.fold_all(0usize, |n, (label, item)| {
        Ok(n + format!("{label:?}{item:?}").len())
    })
}

// by the trait's own parameter, and by one of the method's
trait Pair<A> {
    fn pair<B>(&self, a: A, b: B) -> (A, B);
    fn turned<B>(&self, a: A, b: B) -> (B, A) {
        let (a, b) = self.pair(a, b);
        (b, a)
    }
}

struct Peg<B>(B);

impl<B: Clone> Pair<B> for Peg<B> {
    fn pair<C>(&self, _: B, c: C) -> (B, C) {
        (self.0.clone(), c)
    }
}

fn numbered<B: Clone>(peg: &Peg<B>, other: B) -> ((B, u8), (i64, B)) {
    (peg.pair(other.clone(), 1), peg.turned::<i64>(other, 2))
}

// and by a length
trait Head {
    fn head<const N: usize>(&self) -> [u8; N];
    fn sizes<const N: usize>(&self) -> (usize, usize) {
        (N, self.head::<N>().len())
    }
}

struct Row<const N: usize>([u8; N]);

impl<const N: usize> Head for Row<N> {
    fn head<const M: usize>(&self) -> [u8; M] {
        let mut head = [0; M];
        for at in 0..M.min(N) {
            head[at] = self.0[at];
        }
        head
    }
}

fn two_of<const N: usize>(row: &Row<N>) -> ([u8; 2], (usize, usize)) {
    (row.head(), row.sizes::<5>())
}

fn main() {
    let mut tens = Count(0, 3).mapped(|n| Ok(n as u32 * 10));
    let sum: Result<u64, String> = tens.fold_all(0, |sum, n| Ok(sum + n as u64));
    println!("{sum:?}");
    println!(
        "{:?}",
        Count(0, 2)
            .mapped(|n| Ok(vec![n; n as usize]))
            .with_each("x")
    );
    println!(
        "{:?}",
        Count(7, 12)
            .mapped(|n| Ok(n.to_string()))
            .with_each::<u8>(0)
    );

    let mut kept = Kept {
        label: 'k',
        items: vec![1.5, 2.25],
    };
    println!("{:?}", lengths(&mut kept));
    kept.items.push(4.0);
    println!("{:?}", kept.with_each(Some(7u8)));
    println!("{:?}", numbered(&Peg("peg"), "hole"));
    println!(
        "{:?} {:?}",
        two_of(&Row([1, 2, 3])),
        Row([9; 2]).head::<3>()
    );
}
