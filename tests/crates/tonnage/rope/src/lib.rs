//! What only `hull` stands on, and hands on under another name.

#[derive(Debug, Clone, PartialEq)]
pub struct Coil {
    pub feet: u32,
}

pub mod splice {
    use crate::Coil;

    pub fn joined(one: &Coil, other: &Coil) -> Coil {
        Coil { feet: one.feet + other.feet - LOST }
    }

    pub const LOST: u32 = 2;
}

#[macro_export]
macro_rules! coil {
    ($feet:expr) => {
        $crate::Coil { feet: $feet }
    };
}
