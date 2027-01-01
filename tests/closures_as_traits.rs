// A trait that every closure of a kind has, and other types too. What a closure
// is given is known from the impl that it has the trait by.

trait Step<A, B>: Send {
    fn apply(&self, a: A) -> Result<B, String>;
}
impl<A, B, F: Fn(A) -> Result<B, String> + Send> Step<A, B> for F {
    fn apply(&self, a: A) -> Result<B, String> {
        self(a)
    }
}

struct Doubled;
impl Step<i32, i32> for Doubled {
    fn apply(&self, a: i32) -> Result<i32, String> {
        Ok(a * 2)
    }
}

struct Later<T>(Result<T, String>);

impl<T: Clone> Later<T> {
    fn then<B, F>(&self, step: F) -> Later<B>
    where
        F: Step<T, B> + 'static,
    {
        Later(self.0.clone().and_then(|value| step.apply(value)))
    }
}

fn kept<A, B>(step: impl Step<A, B> + 'static) -> Box<dyn Step<A, B>> {
    Box::new(step)
}

fn every(rows: &Later<Vec<Result<i32, String>>>) -> Later<Vec<i32>> {
    rows.then(|rows| {
        let mut fine = Vec::new();
        for row in rows {
            match row {
                Ok(n) => fine.push(n),
                Err(e) => return Err(e),
            }
        }
        Ok(fine)
    })
}

fn main() {
    println!("{:?}", every(&Later(Ok(vec![Ok(1), Ok(2)]))).0);
    println!(
        "{:?}",
        every(&Later(Ok(vec![Ok(1), Err("lost".to_string())]))).0
    );
    println!(
        "{:?}",
        Later(Ok(4)).then(Doubled).then(|n| Ok(format!("<{n}>"))).0
    );
    println!(
        "{:?}",
        Later(Err::<i32, _>("none".to_string())).then(Doubled).0
    );
    println!(
        "{:?}",
        kept(|word: &'static str| Ok(word.len())).apply("keel")
    );
}
