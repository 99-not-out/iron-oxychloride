// A macro that is called by a path into the standard library is the
// library's own or none: not one of the program's, though the program has
// one by that name, nor one that only `std` has when it is `core` that is
// asked.

macro_rules! hail {
    () => {
        "ahoy"
    };
}

macro_rules! muster {
    ($($hand:ident),*) => {
        ::core::compile_error!("the hands are mustered by number");
    };
}

muster!(cook, bosun);

// (nor is the library's the crate's, to be called by the crate's path)
crate::compile_error!("all hands");

// what each thread has of its own is `std`'s to give, and not `core`'s
core::thread_local! {
    static WATCH: u8 = 4;
}

macro_rules! sounding {
    ($depth:literal) => {
        $depth
    };
    ($other:tt) => {
        ::core::compile_error!("a sounding is a number of fathoms")
    };
}

fn main() {
    core::println!("{}", hail!());
    let answer = ::std::semaphore!(1);
    let hold = core::vec![1, 2];
    let call = std::hail!();
    let log = ::core::format!("{}", 1);
    let checked = core::dbg!(2);
    let stowed = std::muster!(cook);
    let piped = crate::stringify!(all hands);
    let depth: u32 = sounding!(deep) + sounding!(4);
    std::println!("{} {:?} {} {} {} {} {}", answer, hold, call, log, checked, stowed, piped);
    std::println!("{}", depth + WATCH.with(|w| *w) as u32);
}
