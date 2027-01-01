//! `#[macro_export(local_inner_macros)]`: the macros that such a macro calls
//! are those of its own crate, wherever it is called from.

/// What is above the definitions sees no macro but by a path.
mod early {
    /// Of the same name as one that the macro calls, and not the one it means.
    #[allow(unused_macros)]
    macro_rules! tally_one {
        ($($any:tt)*) => {
            "not this one"
        };
    }

    pub fn shopping() -> Vec<String> {
        crate::tally! { 2 eggs, 1 loaf, 12 candles }
    }

    pub fn nothing() -> Vec<String> {
        crate::tally! {}
    }

    pub fn nested() -> String {
        crate::framed!(crate::tally!(3 nails).join("+"))
    }
}

#[macro_export(local_inner_macros)]
macro_rules! tally {
    () => {
        Vec::new()
    };
    ($($n:literal $what:ident),+ $(,)?) => {{
        let mut all = Vec::new();
        $(all.push(tally_one!($n, $what));)+
        // (none of these is a call: `!` is also something else)
        let none = !all.is_empty() && all.len() != 0;
        if none {
            all.push(framed! { all.len() });
        }
        all
    }};
}

#[macro_export(local_inner_macros)]
macro_rules! tally_one {
    (1, $what:ident) => {
        $crate::said!("a", $what)
    };
    ($n:literal, $what:ident) => {
        said![$n, $what]
    };
}

#[doc(hidden)]
#[macro_export]
macro_rules! said {
    ($n:expr, $what:ident) => {
        format!("{} {}", $n, stringify!($what))
    };
}

#[macro_export]
macro_rules! framed {
    ($what:expr) => {
        format!("<{}>", $what)
    };
}

/// Writes functions, each by another macro.
#[macro_export(local_inner_macros)]
macro_rules! makers {
    ($($name:ident)*) => {
        $(maker! { $name })*
    };
}

#[macro_export]
macro_rules! maker {
    ($name:ident) => {
        fn $name() -> &'static str {
            stringify!($name)
        }
    };
}

makers! { joiner glazier }

fn main() {
    println!("{:?}", early::shopping());
    println!("{:?}", early::nothing());
    println!("{}", early::nested());
    println!("{:?}", tally![1 boat]);
    println!("{} {}", joiner(), glazier());
}
