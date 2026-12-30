// A trait's default methods are written where the trait is: what they name
// is what is in sight there, and not what is in sight where a type takes
// them.

mod loom {
    const SPAN: u32 = 3;

    fn warp(n: u32) -> u32 {
        n * SPAN
    }

    fn label() -> &'static str {
        "cloth"
    }

    pub struct Bolt(pub u32);

    #[derive(Debug, PartialEq)]
    pub enum Weave {
        Plain,
        Twill(u32),
    }

    mod shed {
        pub const HEDDLES: usize = 4;

        pub fn lift(n: u32) -> u32 {
            n + 100
        }
    }

    use self::shed::lift as raise;

    pub trait Cloth {
        const PICKS: u32 = SPAN + 1;

        fn threads(&self) -> u32;

        fn width(&self) -> u32 {
            warp(self.threads())
        }

        fn bolt(&self) -> Bolt {
            Bolt(raise(self.threads()))
        }

        fn weave(&self) -> Weave {
            if self.threads() % 2 == 0 {
                Weave::Plain
            } else {
                Weave::Twill(shed::HEDDLES as u32)
            }
        }

        fn wider<T: Cloth>(&self, other: &T) -> u32 {
            warp(self.threads().max(other.threads()))
        }

        fn named() -> &'static str {
            label()
        }
    }

    pub trait Dyed {
        fn shade(&self) -> u32;

        fn deepened(&self) -> u32 {
            super::press::steep(warp(self.shade()))
        }

        fn told(&self) -> String {
            format!("{} of {}", label(), self.deepened())
        }
    }
}

mod press {
    use crate::loom::{Cloth, Dyed};

    pub struct Felt(pub u32);

    // what the trait's own module has a function of the same name as
    pub fn warp(n: u32) -> u32 {
        n
    }

    pub fn steep(n: u32) -> u32 {
        n + 1
    }

    impl Cloth for Felt {
        fn threads(&self) -> u32 {
            self.0
        }
    }

    impl Dyed for Felt {
        fn shade(&self) -> u32 {
            warp(self.0)
        }
    }

    pub struct Lace<T>(pub T);

    impl<T: Cloth> Cloth for Lace<T> {
        const PICKS: u32 = 9;

        fn threads(&self) -> u32 {
            self.0.threads() + 1
        }
    }
}

use loom::{Cloth, Dyed};
use press::{Felt, Lace};

struct Tweed;

impl Cloth for Tweed {
    fn threads(&self) -> u32 {
        7
    }

    fn width(&self) -> u32 {
        1
    }
}

impl Dyed for Tweed {
    fn shade(&self) -> u32 {
        2
    }

    fn deepened(&self) -> u32 {
        40
    }
}

fn main() {
    let felt = Felt(4);
    println!("{} {} {:?} {}", felt.width(), felt.bolt().0, felt.weave(), Felt::PICKS);
    let lace = Lace(Felt(4));
    println!("{} {} {:?} {}", lace.width(), lace.bolt().0, lace.weave(), Lace::<Felt>::PICKS);
    println!("{} {} {:?} {}", Tweed.width(), Tweed.bolt().0, Tweed.weave(), Tweed::PICKS);
    println!("{} {}", felt.wider(&Tweed), Tweed.wider(&lace));
    println!("{} {} {}", Felt::named(), <Lace<Tweed>>::named(), press::warp(5));
    let dyed: Vec<Box<dyn Dyed>> = vec![Box::new(Felt(6)), Box::new(Tweed)];
    for one in &dyed {
        println!("{} {} {}", one.shade(), one.deepened(), one.told());
    }
}
