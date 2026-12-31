#[macro_use]
extern crate bolt as fastener;

use fastener::Bolt;

pub trait Fasten {
    type With;

    fn fasten(&self, with: Self::With) -> String;
}

pub struct Rivet;

impl Fasten for Rivet {
    type With = Bolt;

    fn fasten(&self, with: Bolt) -> String {
        let named = kind!(1 | 6 => ("a one or a six", with.turns));
        format!("rivet beside {}", named(with.size.0))
    }
}

pub fn all<F>(of: &[F], with: F::With) -> Vec<String>
where
    F: Fasten,
    F::With: Clone,
{
    of.iter().map(|f| f.fasten(with.clone())).collect()
}
