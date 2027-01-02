// What a trait is asked with may itself be an associated type, `A:
// Wrap<B::Out>`: what one layer gives is what the next one takes. And which
// impl of a trait a type has may hang on a parameter, as `Index<I>` does.

use std::fmt::Debug;
use std::ops::{Deref, DerefMut, Index, IndexMut};
use std::slice::SliceIndex;

trait Wrap<S> {
    type Out;
    fn wrap(&self, inner: S) -> Self::Out;
}

#[derive(Clone, Debug)]
struct Tag(&'static str);

impl Wrap<String> for Tag {
    type Out = String;
    fn wrap(&self, inner: String) -> String {
        format!("<{}>{inner}</{}>", self.0, self.0)
    }
}

// takes anything that can be shown, and gives text
struct Shown;

impl<S: Debug> Wrap<S> for Shown {
    type Out = String;
    fn wrap(&self, inner: S) -> String {
        format!("{inner:?}")
    }
}

// gives another type than it takes
struct Counted;

impl Wrap<String> for Counted {
    type Out = usize;
    fn wrap(&self, inner: String) -> usize {
        inner.len()
    }
}

impl<S> Wrap<S> for () {
    type Out = S;
    fn wrap(&self, inner: S) -> S {
        inner
    }
}

impl<S, A, B> Wrap<S> for (A, B)
where
    A: Wrap<B::Out>,
    B: Wrap<S>,
{
    type Out = A::Out;
    fn wrap(&self, inner: S) -> Self::Out {
        let (a, b) = self;
        a.wrap(b.wrap(inner))
    }
}

impl<S, A, B, C> Wrap<S> for (A, B, C)
where
    A: Wrap<B::Out>,
    B: Wrap<C::Out>,
    C: Wrap<S>,
{
    type Out = A::Out;
    fn wrap(&self, inner: S) -> Self::Out {
        let (a, b, c) = self;
        a.wrap((b, c).wrap(inner))
    }
}

impl<'a, S, W: Wrap<S>> Wrap<S> for &'a W {
    type Out = W::Out;
    fn wrap(&self, inner: S) -> W::Out {
        (**self).wrap(inner)
    }
}

// the same by a struct of two
struct Stack<Inner, Outer> {
    inner: Inner,
    outer: Outer,
}

impl<S, Inner, Outer> Wrap<S> for Stack<Inner, Outer>
where
    Inner: Wrap<S>,
    Outer: Wrap<Inner::Out>,
{
    type Out = Outer::Out;
    fn wrap(&self, service: S) -> Self::Out {
        let inner = self.inner.wrap(service);
        self.outer.wrap(inner)
    }
}

struct Builder<L> {
    layer: L,
}

impl Builder<()> {
    fn new() -> Self {
        Builder { layer: () }
    }
}

impl<L> Builder<L> {
    fn layer<T>(self, layer: T) -> Builder<Stack<T, L>> {
        Builder {
            layer: Stack {
                inner: layer,
                outer: self.layer,
            },
        }
    }
    fn service<S>(&self, service: S) -> L::Out
    where
        L: Wrap<S>,
    {
        self.layer.wrap(service)
    }
}

fn both_ways<S: Clone, W>(w: &W, s: S) -> (W::Out, W::Out)
where
    W: Wrap<S>,
{
    (w.wrap(s.clone()), (&w).wrap(s))
}

// a row that can be asked for whatever a slice can be
struct Row<T> {
    of: Vec<T>,
}

impl<T> Deref for Row<T> {
    type Target = [T];
    fn deref(&self) -> &[T] {
        &self.of
    }
}

impl<T> DerefMut for Row<T> {
    fn deref_mut(&mut self) -> &mut [T] {
        &mut self.of
    }
}

impl<T, I: SliceIndex<[T]>> Index<I> for Row<T> {
    type Output = <I as SliceIndex<[T]>>::Output;
    fn index(&self, index: I) -> &Self::Output {
        &self.deref()[index]
    }
}

impl<T, I: SliceIndex<[T]>> IndexMut<I> for Row<T> {
    fn index_mut(&mut self, index: I) -> &mut Self::Output {
        &mut self.deref_mut()[index]
    }
}

struct Plain<T>(Vec<T>);

impl<T, I> Index<I> for Plain<T>
where
    I: SliceIndex<[T]>,
{
    type Output = I::Output;
    fn index(&self, index: I) -> &I::Output {
        &self.0[index]
    }
}

fn main() {
    let word = || "ahoy".to_string();
    println!("{}", (Tag("b"), Tag("i")).wrap(word()));
    println!("{}", (Counted, Tag("i")).wrap(word()));
    println!("{}", (Shown, Counted, Tag("i")).wrap(word()));
    println!("{}", (Tag("p"), Shown, Counted).wrap(word()));
    println!("{:?}", both_ways(&(Tag("u"), Shown), 7u8));

    let built = Builder::new()
        .layer(Tag("outer"))
        .layer(Counted)
        .layer(Tag("inner"));
    println!("{}", Builder::new().layer(Tag("only")).service(word()));
    println!(
        "{}",
        Builder::new().layer(Shown).layer(Counted).service(word())
    );
    println!("{}", built.layer.inner.wrap(word()));

    let mut row = Row {
        of: vec![1, 2, 3, 4],
    };
    row[0] = 10;
    row[2..].reverse();
    println!("{} {:?} {:?} {}", row[0], &row[1..], &row[..2], row.len());
    let plain = Plain(vec!['a', 'b', 'c']);
    println!("{} {:?}", plain[1], &plain[1..=2]);
}
