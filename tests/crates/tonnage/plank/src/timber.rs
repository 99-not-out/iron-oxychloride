#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub enum Timber {
    Oak,
    Pine,
    Other(u32),
}

impl Timber {
    pub(super) fn density(self) -> u32 {
        match self {
            Timber::Oak => 9,
            Timber::Pine => 5,
            Timber::Other(n) => n,
        }
    }
}
