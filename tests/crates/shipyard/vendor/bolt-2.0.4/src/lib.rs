//! Another version, whose `Bolt` is another type.
#[derive(Debug, Clone, Default)]
pub struct Bolt {
    pub size: f64,
}

pub const VERSION: &'static str = concat!(
    "v",
    env!("CARGO_PKG_VERSION_MAJOR"),
    ".",
    env!("CARGO_PKG_VERSION_MINOR")
);

pub trait Fits<T> {
    fn fits(&self, hole: &T) -> bool;
}

impl Fits<f64> for Bolt {
    fn fits(&self, hole: &f64) -> bool {
        self.size <= *hole
    }
}
