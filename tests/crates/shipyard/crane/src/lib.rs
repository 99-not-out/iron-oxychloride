extern crate bolt;

pub mod prelude {
    pub use super::{Crane, Lift};
    pub use bolt::*;
}

pub trait Lift {
    fn lift(&mut self, tons: u32) -> Result<u32, String>;
}

#[derive(Debug, Default)]
pub struct Crane {
    pub bolts: Vec<bolt::Bolt>,
    load: u32,
}

impl Crane {
    pub fn with(n: usize) -> Crane {
        Crane {
            bolts: vec![bolt::made(); n],
            ..Default::default()
        }
    }

    fn most(&self) -> u32 {
        let tall = if cfg!(feature = "tall") { 2 } else { 1 };
        self.bolts.len() as u32 * tall
    }
}

impl Lift for Crane {
    fn lift(&mut self, tons: u32) -> Result<u32, String> {
        if self.load + tons > self.most() {
            Err(format!("{} is more than {}", self.load + tons, self.most()))
        } else {
            self.load += tons;
            Ok(self.load)
        }
    }
}
