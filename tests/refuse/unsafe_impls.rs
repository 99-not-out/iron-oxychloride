// A trait that is `unsafe` to implement is implemented by an `unsafe impl`,
// and no other trait is; and what a trait says of its functions, whether they
// are `unsafe` to call, each impl says of them too.

/// Whoever implements this promises that `as_bytes` hides nothing.
unsafe trait Plain {
    fn as_bytes(&self) -> Vec<u8>;
}

trait Named {
    fn name(&self) -> String;
}

struct Coin(u8);

impl Plain for Coin {
    fn as_bytes(&self) -> Vec<u8> {
        vec![self.0]
    }
}

unsafe impl Named for Coin {
    fn name(&self) -> String {
        String::from("coin")
    }
}

unsafe impl Plain for u8 {
    fn as_bytes(&self) -> Vec<u8> {
        vec![*self]
    }
}

struct Purse<T>(Vec<T>);

impl<T: Plain> Plain for Purse<T> {
    fn as_bytes(&self) -> Vec<u8> {
        self.0.iter().flat_map(|one| one.as_bytes()).collect()
    }
}

// `Send` and `Sync` are such traits.
impl Send for Coin {}
unsafe impl Sync for Coin {}

unsafe impl Clone for Coin {
    fn clone(&self) -> Coin {
        Coin(self.0)
    }
}

fn main() {
    println!("{:?} {}", Purse(vec![Coin(1)]).as_bytes(), Coin(2).name());
}
