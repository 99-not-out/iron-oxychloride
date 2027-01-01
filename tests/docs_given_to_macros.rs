// To a macro, a comment that documents something is the attribute it stands
// for: `/// A quay` is `#[doc = " A quay"]`, and a rule may ask for it.

macro_rules! documented {
    ($(#[$meta:meta])* $vis:vis struct $name:ident { $($(#[doc = $line:literal])* $field:ident),* $(,)? }) => {
        $(#[$meta])*
        #[derive(Debug, Default)]
        $vis struct $name { $($(#[doc = $line])* $field: u32),* }

        impl $name {
            const METAS: &'static [&'static str] = &[$(stringify!($meta)),*];
            const FIELDS: &'static [(&'static str, &'static [&'static str])] =
                &[$((stringify!($field), &[$($line),*])),*];
        }
    };
}

documented! {
    /// Where ships lie.
    ///
    /// It says "quay", and `r#"quay"#`.
    #[allow(dead_code)]
    /** In the old
    way. */
    pub struct Berth {
        /// How deep it is,
        /// at low water
        depth,
        // (this says nothing to a macro, and nor does the next)
        //// how long
        length,
        #[doc = "by hand"]
        width
    }
}

macro_rules! count {
    () => { 0 };
    ($first:tt $($rest:tt)*) => { 1 + count!($($rest)*) };
}

macro_rules! first_line {
    ($(#[doc = $line:expr])+ $rest:ident) => { [$($line),+][0].trim() };
    ($other:ident) => { stringify!($other) };
}

// One macro hands what it was given to another.
macro_rules! through {
    ($($all:tt)*) => { first_line!($($all)*) };
}

macro_rules! of_the_module {
    (#![doc = $line:literal] $name:ident) => { concat!(stringify!($name), ":", $line) };
}

// And one that a rule has before what it writes documents that.
macro_rules! writes {
    ($name:ident) => {
        /// What the macro wrote.
        fn $name() -> &'static str {
            through!(
                /// Written inside
                inner
            )
        }
    };
}

writes!(written);

fn main() {
    for meta in Berth::METAS {
        println!("{meta}");
    }
    for (field, lines) in Berth::FIELDS {
        println!("{field}: {lines:?}");
    }
    println!("{:?}", Berth::default());

    println!("{}", count!(/// one
        two // three
        three));
    println!("{} / {}", through!(/** the first */ /// the second
        x), through!(plain));
    println!("{}", of_the_module!(//! about it
        quay));
    println!("{}", written());
}
