// A method that a trait provides to the types that meet its own `where` is not there to
// be called on one that does not: E0277, where it is called.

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
    fn weighed<T: From<u32>>(&self) -> T
    where
        Self: Laden,
    {
        T::from(self.length() + self.load())
    }
}

struct Quay(u32);
struct Slipway(u32);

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

// A type parameter is asked the same, where the body is written.
fn worked<B: Berth>(berth: &B) -> u32 {
    berth.strained() * 2
}

fn main() {
    println!("{}", Quay(40).strained());
    println!("{}", Slipway(9).strained());
    println!("{}", Slipway(9).length());
    let slipway = Slipway(3);
    let lent = &slipway;
    println!("{}", lent.strained());
    println!("{}", Berth::strained(&Slipway(5)));
    println!("{}", <Slipway as Berth>::strained(&slipway));
    println!("{}", Slipway::strained(&slipway));
    println!("{}", <Slipway>::strained(&slipway));
    let by_type = Slipway::strained;
    let by_trait = <Slipway as Berth>::strained;
    println!("{}", worked(&Quay(1)));
    let whole: u64 = slipway.weighed();
}
