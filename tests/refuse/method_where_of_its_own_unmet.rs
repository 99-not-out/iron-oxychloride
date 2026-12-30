// A method may ask more of its type's parameters than its impl does, with a `where` of its
// own. Called on a type that has not got it, that is a bound that is not met (E0277), and
// not a method that is missing (E0599), which is what an unmet bound of the impl is.
use std::fmt::Display;

struct Opaque;

struct Crate<T>(T);

impl<T> Crate<T> {
    fn listed(&self) -> String
    where
        T: Display,
    {
        format!("[{}]", self.0)
    }

    fn kept(&self) -> String
    where
        T: Display + Clone,
    {
        format!("[{}]", self.0.clone())
    }

    // (what is handed over is of the type as well: it is still the method that is pointed at)
    fn beside(&self, other: T) -> String
    where
        T: Display,
    {
        format!("[{} {}]", self.0, other)
    }

    // (and a parameter of the method's own is asked of what is handed over for it)
    fn tagged<L>(&self, label: L) -> String
    where
        T: Clone,
        L: Display,
    {
        let _ = self.0.clone();
        format!("[{}]", label)
    }
}

struct Pair<A, B>(A, B);

impl<A, B> Pair<A, B> {
    fn second(&self) -> String
    where
        B: Display,
    {
        format!("{}", self.1)
    }
}

struct Shelf<T>(T);

impl<T: Display> Shelf<T> {
    fn shown(&self) -> String {
        format!("{}", self.0)
    }
}

struct Rack<T>(T);

impl<T> Rack<T>
where
    T: Display,
{
    fn shown(&self) -> String {
        format!("{}", self.0)
    }
}

fn its_own() {
    let c = Crate(Opaque);
    c.listed();
}

fn its_own_twice() {
    let c = Crate(Opaque);
    c.kept();
}

fn of_the_second() {
    let p = Pair(1u8, Opaque);
    p.second();
}

fn with_one_more() {
    let c = Crate(Opaque);
    c.beside(Opaque);
}

fn of_the_methods_own() {
    let c = Crate(3u8);
    c.tagged(Opaque);
}

fn of_both() {
    let c = Crate(Opaque);
    c.tagged(Opaque);
}

fn by_its_path() {
    let c = Crate(Opaque);
    Crate::<Opaque>::listed(&c);
}

fn the_impls() {
    let s = Shelf(Opaque);
    s.shown();
}

fn the_impls_where() {
    let r = Rack(Opaque);
    r.shown();
}

fn main() {
    its_own();
    its_own_twice();
    of_the_second();
    with_one_more();
    of_the_methods_own();
    of_both();
    by_its_path();
    the_impls();
    the_impls_where();
    println!("{}", Crate(3u8).listed());
}
