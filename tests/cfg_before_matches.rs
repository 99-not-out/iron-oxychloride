// What a `#[cfg]` leaves out ends where the statement does, though its
// condition has braces of its own; a literal may be written by `stringify!` or
// `concat!` where a pattern is; and a macro may be given what a `cfg` asks.

macro_rules! of_each_width {
    ($($width:literal $name:ident;)*) => {
        $(
            #[cfg(target_has_atomic = $width)]
            fn $name() -> &'static str {
                $width
            }

            #[cfg(not(target_has_atomic = $width))]
            fn $name() -> &'static str {
                concat!("no ", $width)
            }
        )*
    };
}

of_each_width! {
    "8" byte;
    "ptr" pointer;
    "4096" page;
}

macro_rules! named {
    ($($name:ident => $number:literal),*) => {
        fn number_of(text: &str) -> Option<u32> {
            match text {
                $(stringify!($name) => Some($number),
                  concat!("the ", stringify!($name)) => Some($number + 100),)*
                _ => None,
            }
        }
    };
}

named!(quay => 1, buoy => 2);

fn left_out(depth: Option<u32>) -> u32 {
    let mut seen = 0;

    #[cfg(any())]
    if match depth { Some(n) => n > 3, None => false } && seen == 0 {
        seen += 1;
    } else if { seen == 0 } {
        seen += 2;
    } else {
        seen += 4;
    }

    #[cfg(any())]
    while !match depth { Some(_) => true, None => unsafe { true } } {
        seen += 8;
    }

    #[cfg(any())]
    for _ in match match depth { Some(n) => n, None => 3 } { n => 0..n } {
        seen += 16;
    }

    #[cfg(all())]
    if match depth { Some(n) => n > 3, None => false } && seen == 0 {
        seen += 32;
    }

    #[cfg(not(all()))]
    match match depth { Some(n) => n, None => 3 } {
        _ => seen += 64,
    }

    seen
}

fn main() {
    println!("{} {} {}", byte(), pointer(), page());
    println!("{:?} {:?} {:?}", number_of("quay"), number_of("the buoy"), number_of("hull"));
    println!("{} {}", left_out(Some(5)), left_out(None));
    if let (concat!("a", 1), stringify!(x + y)) = ("a1", "x + y") {
        println!("both");
    }
    println!("{}", cfg!(target_has_atomic));
}
