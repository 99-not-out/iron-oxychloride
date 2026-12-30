// PartialEq provides `ne`, and PartialOrd `lt`, `le`, `gt` and `ge`: each is what its
// operator calls. An impl may write one again, and then `!=` or `<` calls what it wrote.
use std::cmp::Ordering;

#[derive(Debug)]
struct Odd(u32);

impl PartialEq for Odd {
    fn eq(&self, other: &Odd) -> bool {
        println!("  eq of {} and {}", self.0, other.0);
        self.0 == other.0
    }
    fn ne(&self, other: &Odd) -> bool {
        println!("  ne of {} and {}", self.0, other.0);
        self.0 != other.0
    }
}

impl PartialOrd for Odd {
    fn partial_cmp(&self, other: &Odd) -> Option<Ordering> {
        println!("  partial_cmp of {} and {}", self.0, other.0);
        self.0.partial_cmp(&other.0)
    }
    fn lt(&self, other: &Odd) -> bool {
        println!("  lt of {} and {}", self.0, other.0);
        self.0 < other.0
    }
    fn ge(&self, other: &Odd) -> bool {
        println!("  ge of {} and {}", self.0, other.0);
        self.0 >= other.0
    }
}

// (one that writes only what it must: the rest is what the traits provide)
#[derive(Debug)]
struct Plain(u32);

impl PartialEq for Plain {
    fn eq(&self, other: &Plain) -> bool {
        println!("  eq of plain {} and {}", self.0, other.0);
        self.0 == other.0
    }
}

impl PartialOrd for Plain {
    fn partial_cmp(&self, other: &Plain) -> Option<Ordering> {
        println!("  partial_cmp of plain {} and {}", self.0, other.0);
        self.0.partial_cmp(&other.0)
    }
}

// (and one with another type on the right)
impl PartialEq<u32> for Odd {
    fn eq(&self, other: &u32) -> bool {
        self.0 == *other
    }
    fn ne(&self, other: &u32) -> bool {
        println!("  ne of {} and the number {}", self.0, other);
        self.0 != *other
    }
}

fn apart<A: PartialEq<B>, B>(a: &A, b: &B) -> bool {
    a != b
}

fn below<T: PartialOrd>(a: &T, b: &T) -> bool {
    a < b
}

fn main() {
    println!("{}", Odd(1) != Odd(2));
    println!("{}", Odd(1) == Odd(2));
    println!("{}", Odd(1) < Odd(2));
    println!("{}", Odd(1) > Odd(2));
    println!("{}", Odd(1) <= Odd(2));
    println!("{}", Odd(1) >= Odd(2));
    println!("{}", Odd(1).ne(&Odd(1)));
    println!("{}", Odd(3).lt(&Odd(4)));
    println!("{}", Odd(3).le(&Odd(4)));
    println!("{}", Odd(5) != 5);
    println!("{}", Odd(5) == 6);
    println!("{}", apart(&Odd(1), &Odd(1)));
    println!("{}", apart(&Odd(1), &2u32));
    println!("{}", below(&Odd(1), &Odd(2)));

    println!("{}", Plain(1) != Plain(2));
    println!("{}", Plain(1) < Plain(2));
    println!("{}", Plain(2).ge(&Plain(2)));
    println!("{}", Plain(1).ne(&Plain(1)));
    println!("{}", apart(&Plain(1), &Plain(2)));
    println!("{}", below(&Plain(2), &Plain(1)));
}
