// Of several macros with one name, each under a #[cfg], the crate has the
// one whose condition holds: and has it from the top of the file, whichever
// of them is written first. An attribute that is itself conditional counts
// when its condition holds.

fn above() -> String {
    format!("{} on the {}", crate::berth!(), crate::tide!())
}

#[cfg(any())]
#[macro_export]
macro_rules! berth {
    () => {
        "the dry dock"
    };
}

#[cfg(all())]
#[macro_export]
macro_rules! berth {
    () => {
        "the fitting-out quay"
    };
}

#[cfg(any())]
#[macro_export]
macro_rules! berth {
    () => {
        "the breaker's yard"
    };
}

#[cfg(any())]
mod laid_up {
    #[macro_export]
    macro_rules! berth {
        () => {
            "the mud"
        };
    }
}

#[cfg_attr(all(), macro_export)]
macro_rules! tide {
    () => {
        "flood"
    };
}

#[cfg(any())]
fn never() {
    #[macro_export]
    macro_rules! tide {
        () => {
            "ebb"
        };
    }
}

fn main() {
    println!("{}", above());
    println!("{}", crate::berth!());
}
