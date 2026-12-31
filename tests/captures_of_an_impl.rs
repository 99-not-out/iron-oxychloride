// edition:2024

// `impl Iterator<Item = T> + use<'a, T>`: which lifetimes and types what is
// handed back may hold on to.
struct Log {
    lines: Vec<String>,
}

impl Log {
    fn longer_than<'a>(&'a self, n: &usize) -> impl Iterator<Item = &'a str> + use<'a> {
        let n = *n;
        self.lines
            .iter()
            .map(|line| line.as_str())
            .filter(move |line| line.len() > n)
    }

    fn count(&self) -> impl Fn(usize) -> usize + use<> {
        let count = self.lines.len();
        move |more| count + more
    }
}

fn paired<'a, T: Copy, U: Clone + 'a>(
    items: &'a [T],
    with: U,
) -> impl use<'a, T, U> + Iterator<Item = (T, U)> {
    items.iter().map(move |item| (*item, with.clone()))
}

fn main() {
    let count;
    {
        let log = Log {
            lines: vec!["calm".into(), "wind rising".into(), "gale at noon".into()],
        };
        let long = log.longer_than(&{ 2 + 3 });
        println!("{:?}", long.collect::<Vec<_>>());
        count = log.count();
    }
    println!("{}", count(4));
    println!("{:?}", paired(&[1, 2], "x".to_string()).collect::<Vec<_>>());
}
