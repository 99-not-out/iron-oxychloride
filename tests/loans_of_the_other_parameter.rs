// A value of a type with several parameters holds what it was lent under
// whichever of them can hold it: what a function hands back of another
// parameter's type holds none of it, and outlives what was lent.

struct Either<L, R> {
    left: Option<L>,
    right: Option<R>,
}

impl<L, R> Either<L, R> {
    fn into_left(self) -> Option<L> {
        self.left
    }

    fn left_or(&self, spare: L) -> L
    where
        L: Copy,
    {
        self.left.unwrap_or(spare)
    }
}

fn first<A, B>(pair: (A, B)) -> A {
    pair.0
}

fn by_value_of_self() -> Option<u8> {
    let kept;
    {
        let short = String::from("short");
        let both: Either<u8, &str> = Either { left: Some(1), right: Some(short.as_str()) };
        println!("{:?}", both.right);
        kept = both.into_left();
    }
    kept
}

fn through_a_reference_to_self() -> u8 {
    let kept;
    {
        let short = String::from("short");
        let both: Either<u8, &str> = Either { left: None, right: Some(short.as_str()) };
        kept = both.left_or(9);
        println!("{:?}", both.right);
    }
    kept
}

fn of_a_tuple() -> u8 {
    let kept;
    {
        let short = String::from("short");
        kept = first((7u8, short.as_str()));
    }
    kept
}

fn of_a_result() -> (Option<u8>, Option<u32>, u8) {
    let error;
    let value;
    let either;
    {
        let short = String::from("short");
        let landed: Result<&str, u8> = Ok(short.as_str());
        error = landed.err();
        let lost: Result<u32, &str> = Err(short.as_str());
        value = lost.ok();
        let again: Result<u8, &str> = Err(short.as_str());
        either = again.unwrap_or(4);
    }
    (error, value, either)
}

fn main() {
    println!("{:?}", by_value_of_self());
    println!("{}", through_a_reference_to_self());
    println!("{}", of_a_tuple());
    println!("{:?}", of_a_result());
}
