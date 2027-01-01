// Inside an impl of a trait the trait's methods can be called, whether or not
// a `use` has brought the trait in.

mod said {
    use std::fmt;

    pub enum Order {
        Ready,
        Held(u8),
    }

    impl fmt::Debug for Order {
        fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
            let word = match self {
                Order::Ready => "ready",
                Order::Held(_) => "held",
            };
            word.fmt(f)
        }
    }

    impl fmt::Display for Order {
        fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
            match self {
                Order::Ready => "ready".fmt(f),
                Order::Held(days) => days.fmt(f),
            }
        }
    }

    pub struct Tagged<T>(pub T);

    impl<T: fmt::LowerHex> fmt::LowerHex for Tagged<T> {
        fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
            f.write_str("#")?;
            self.0.fmt(f)
        }
    }
}

mod weights {
    pub trait Weigh {
        fn weigh(&self) -> u32;
    }

    impl Weigh for u32 {
        fn weigh(&self) -> u32 {
            *self
        }
    }
}

struct Crate(Vec<u32>);

impl weights::Weigh for Crate {
    fn weigh(&self) -> u32 {
        self.0.iter().map(|one| one.weigh()).sum::<u32>() + 1
    }
}

fn main() {
    use said::{Order, Tagged};
    println!("{:?} {:?}", Order::Ready, Order::Held(3));
    println!("{} {:>4}|", Order::Ready, Order::Held(3));
    println!("{:x} {:#x}", Tagged(255), Tagged(255u8));
    println!("{}", weights::Weigh::weigh(&Crate(vec![4, 5])));
}
