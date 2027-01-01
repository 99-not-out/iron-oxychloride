// Items that a macro matched as items, and that it then writes under a `#[cfg]`
// that does not hold: each is left out whole, with a `;` at its end or not.

macro_rules! under {
    ($on:meta => $($item:item)*) => {
        $(#[$on] $item)*
    };
}

// One condition after another, each taken where no earlier one was.
macro_rules! choose {
    ($(if $on:meta { $($item:item)* })else* else { $($last:item)* }) => {
        choose! { @next () $(($on) { $($item)* })* () { $($last)* } }
    };
    (@next ($($no:meta)*)) => {};
    (@next ($($no:meta)*) ($($on:meta)?) { $($item:item)* } $($rest:tt)*) => {
        under! { cfg(all($($on,)? not(any($($no),*)))) => $($item)* }
        choose! { @next ($($no)* $($on)?) $($rest)* }
    };
}

under! { cfg(windows) =>
    use std::fmt as shown;
    const DEPTH: u32 = 1;
    struct Unit;
    struct Pair(u8, u8);
    mod slip { pub fn name() -> &'static str { "slip" } }
    type Row = Vec<u8>;
}
under! { cfg(not(windows)) =>
    use std::cmp as shown;
    const DEPTH: u32 = 2;
    struct Unit;
    struct Pair(u8, u8);
}

choose! {
    if target_os = "nowhere" {
        mod one { pub const NAME: &str = "one"; }
        use one as berth;
    } else if not(windows) {
        mod two { pub const NAME: &str = "two"; }
        use two as berth;
    } else {
        mod three { pub const NAME: &str = "three"; }
        use three as berth;
    }
}

fn main() {
    let Pair(a, b) = Pair(3, 4);
    let Unit = Unit;
    println!("{} {DEPTH} {}", berth::NAME, shown::max(a, b));
    under! { cfg(windows) => static LOST: u8 = 1; fn lost() {} }
    under! { cfg(not(windows)) => static KEPT: u8 = 5; }
    println!("{KEPT}");
}
