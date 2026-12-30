// std::prelude: the names that a program has without a `use`. Those of
// `rust_2021` are what a program is given here, since a program is read as
// one of the 2021 edition.

#[core] pub mod v1;
#[core] pub mod rust_2021;

// (the editions before 2021 have what `v1` has, and the one after it what
// 2021 has and two traits of `future` more)
#[core] pub mod rust_2015 { pub use super::v1::*; }
#[core] pub mod rust_2018 { pub use super::v1::*; }
#[core] pub mod rust_2024 {
    pub use super::rust_2021::*;
    pub use crate::future::{Future, IntoFuture};
}
