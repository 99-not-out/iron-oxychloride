// A method that a trait provides may ask more of `Self` than the trait does, in a `where`
// of its own. It is there for the types that meet that, and no mistake for the others.

use std::fmt::Debug;

trait Laden {
    fn load(&self) -> u32;
}

trait Berth {
    fn length(&self) -> u32;

    fn strained(&self) -> u32
    where
        Self: Laden,
    {
        self.length() + self.load()
    }

    fn described(&self) -> String
    where
        Self: Debug + Laden,
    {
        format!("{:?} carrying {}", self, self.load())
    }

    fn spare() -> Self
    where
        Self: Default,
    {
        Self::default()
    }

    fn halved(&self) -> u32
    where
        Self: Sized,
    {
        self.length() / 2
    }

    // One with a type parameter of its own besides.
    fn weighed<T: From<u32>>(&self) -> T
    where
        Self: Laden,
    {
        T::from(self.length() + self.load())
    }
}

#[derive(Debug, Default)]
struct Quay(u32);

struct Slipway(u32);

#[derive(Debug)]
struct Pontoon<T>(T);

impl Berth for Quay {
    fn length(&self) -> u32 {
        self.0
    }
}

impl Laden for Quay {
    fn load(&self) -> u32 {
        500
    }
}

impl Berth for Slipway {
    fn length(&self) -> u32 {
        self.0
    }
}

impl<T> Berth for Pontoon<T> {
    fn length(&self) -> u32 {
        7
    }
}

impl Laden for Pontoon<u8> {
    fn load(&self) -> u32 {
        self.0 as u32
    }
}

fn worked<B: Berth + Laden>(berth: &B) -> u32 {
    berth.strained() * 2
}

fn main() {
    let quay = Quay(40);
    println!("{} {} {}", quay.strained(), quay.described(), quay.halved());
    println!("{:?} {}", Quay::spare(), <Quay as Berth>::spare().length());
    let slipway = Slipway(9);
    println!("{} {}", slipway.length(), slipway.halved());
    let laden = Pontoon(3u8);
    let empty = Pontoon("nothing");
    println!("{} {} {}", laden.strained(), laden.described(), empty.length());
    println!("{} {}", worked(&quay), worked(&laden));
    let whole: u64 = quay.weighed();
    println!("{} {}", whole, laden.weighed::<f64>());
}
