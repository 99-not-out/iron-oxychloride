// A value of a type with several parameters holds what it was lent under
// whichever of them can hold it: where only one of them stands for a type
// that holds a reference, what a function hands back of that parameter's
// type holds the loan.

struct Either<L, R> {
    left: Option<L>,
    right: Option<R>,
}

impl<L, R> Either<L, R> {
    fn into_right(self) -> Option<R> {
        self.right
    }

    fn right_or(&self, spare: R) -> R
    where
        R: Copy,
    {
        self.right.unwrap_or(spare)
    }
}

fn second<A, B>(pair: (A, B)) -> B {
    pair.1
}

fn swapped<A, B>(pair: (A, B)) -> (B, A) {
    (pair.1, pair.0)
}

fn by_value_of_self() {
    let kept;
    {
        let short = String::from("short");
        let both: Either<u8, &str> = Either { left: Some(1), right: Some(short.as_str()) };
        kept = both.into_right();
    }
    println!("{:?}", kept);
}

fn through_a_reference_to_self() {
    let kept;
    {
        let short = String::from("short");
        let both: Either<u8, &str> = Either { left: None, right: Some(short.as_str()) };
        kept = both.right_or("spare");
        println!("{:?}", both.left);
    }
    println!("{}", kept);
}

fn of_a_tuple() {
    let kept;
    {
        let short = String::from("short");
        kept = second((7u8, short.as_str()));
    }
    println!("{}", kept);
}

fn of_both_ways_round() {
    let kept;
    {
        let short = String::from("short");
        kept = swapped((7u8, short.as_str()));
    }
    println!("{:?}", kept);
}

fn main() {
    by_value_of_self();
    through_a_reference_to_self();
    of_a_tuple();
    of_both_ways_round();
}
