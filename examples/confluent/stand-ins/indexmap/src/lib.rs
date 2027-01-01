//! A stand-in for the crate `indexmap`: a map and a set that keep the order
//! in which things were put into them.

pub mod map;
pub mod set;
mod table;

pub use map::IndexMap;
pub use set::IndexSet;
