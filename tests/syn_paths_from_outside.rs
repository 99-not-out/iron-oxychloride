// A path that begins with `::` starts outside the program, where the
// standard library's crates are and nothing else is: `::core` and `::std`
// are those, whatever modules of its own the program calls so. Without the
// `::`, a name is looked for in the program first.

mod core {
    pub mod cmp {
        // not what the library's `max` does
        pub fn max(a: i32, b: i32) -> i32 {
            a * 100 + b
        }
    }

    pub mod mem {
        pub fn swap(a: &mut u8, b: &mut u8) {
            *a += 10;
            *b += 20;
        }
    }
}

mod std {
    pub mod string {
        pub struct String(pub u8);
    }
}

mod scales {
    // (in a module that has no `core` of its own, there is only the library's)
    pub fn heavier(a: u32, b: u32) -> u32 {
        ::core::cmp::max(a, b).max(core::cmp::max(a, b))
    }
}

struct Weighed(::core::option::Option<u16>);

// in something generic, which is compiled for each type that it is used with
fn widest<T: ::core::convert::Into<i32>>(a: T, b: T) -> i32 {
    ::core::cmp::max(a.into(), b.into())
}

// and where a macro writes it
macro_rules! bigger {
    ($a:expr, $b:expr) => {
        ::core::cmp::max($a, $b)
    };
    (ours: $a:expr, $b:expr) => {
        $crate::core::cmp::max($a, $b)
    };
}

macro_rules! of_path {
    ($f:path, $a:expr, $b:expr) => {
        $f($a, $b)
    };
}

fn label(text: &str) -> ::std::string::String {
    ::std::string::String::from(text)
}

fn main() {
    // in an expression
    println!("{} {}", ::core::cmp::max(3, 4), core::cmp::max(3, 4));
    println!("{} {}", self::core::cmp::max(1, 2), crate::core::cmp::max(2, 1));
    println!("{}", scales::heavier(5, 6));

    println!("{} {}", widest(7u8, 9u8), widest(-3i16, -8i16));
    println!("{} {}", bigger!(1, 2), bigger!(ours: 1, 2));
    println!("{} {}", of_path!(::core::cmp::max, 8, 9), of_path!(core::cmp::max, 8, 9));

    // in a type, and in a pattern
    let far: ::core::option::Option<u8> = ::core::option::Option::Some(7);
    match far {
        ::core::option::Option::Some(n) => println!("some {}", n),
        ::core::option::Option::None => println!("none"),
    }
    if let Weighed(::core::option::Option::Some(grams)) = Weighed(Some(250)) {
        println!("{} g", grams);
    }

    // what is called is the library's, or the program's
    let (mut a, mut b) = (1u8, 2u8);
    ::core::mem::swap(&mut a, &mut b);
    println!("{} {}", a, b);
    core::mem::swap(&mut a, &mut b);
    println!("{} {}", a, b);

    // in a `use`
    {
        use ::core::cmp::max;
        println!("{}", max(5, 6));
    }
    {
        use core::cmp::max;
        println!("{}", max(5, 6));
    }

    // with types given, and in a struct's fields
    let empty = ::std::vec::Vec::<u8>::new();
    println!("{} {} {}", empty.len(), label("brass"), std::string::String(9).0);
}
