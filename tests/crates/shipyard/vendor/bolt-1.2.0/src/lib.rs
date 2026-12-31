//! The bolt that most of the yard uses.
#[macro_use]
mod making;
pub mod sizes;

pub use making::Bolt;

#[macro_export]
macro_rules! kind {
    ($($p:pat)|+ => $value:expr) => {
        |size: u32| match size {
            $($p)|+ => $crate::said(&$value),
            _ => $crate::__other!(size),
        }
    };
}

#[doc(hidden)]
#[macro_export]
macro_rules! __other {
    ($size:expr) => {
        format!("{} of {}", $crate::sizes::name($size), module_path!())
    };
}

pub fn said<T: ::std::fmt::Debug>(value: &T) -> String {
    format!("{:?}", value)
}

pub const VERSION: &'static str = env!("CARGO_PKG_VERSION");

pub fn features() -> Vec<&'static str> {
    let mut on = Vec::new();
    if cfg!(feature = "zinc") {
        on.push("zinc");
    }
    if cfg!(feature = "brass") {
        on.push("brass");
    }
    if cfg!(feature = "plain") {
        on.push("plain");
    }
    if cfg!(feature = "thread") {
        on.push("thread");
    }
    if cfg!(feature = "fine") {
        on.push("fine");
    }
    if cfg!(test) {
        on.push("test");
    }
    on
}

pub fn made() -> Bolt {
    bolt_of!(8)
}
