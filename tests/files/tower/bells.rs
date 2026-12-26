// The bells of the tower: `tower` marks this module #[macro_use], so `strike!`
// is known in the rest of `tower`, and no further.

macro_rules! strike {
    ($bells:expr) => {
        format!("{} bells", $bells)
    };
}

pub fn watch() -> String {
    strike!(4)
}
