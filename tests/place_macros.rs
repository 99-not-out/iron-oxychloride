// line!, column!, file! and module_path! say where they are called. In what
// a macro writes that is where the macro was called, however many macros
// stand between, and not where any of them was written.

macro_rules! here {
    () => {
        (line!(), column!())
    };
}

macro_rules! twice_removed {
    () => {
        here!()
    };
}

macro_rules! given {
    ($place:expr) => {
        $place
    };
}

mod chart_room {
    pub fn whereabouts() -> &'static str {
        module_path!()
    }

    pub mod drawer {
        macro_rules! labelled {
            () => {
                module_path!()
            };
        }

        pub fn whereabouts() -> &'static str {
            module_path!()
        }

        pub fn label() -> &'static str {
            labelled!()
        }
    }
}

fn main() {
    let first = line!();
    println!("{}", first);
    println!("{} {}", line!(), column!());
    println!("{:?}", here!());
    println!("{:?}", twice_removed!());
    // (what a macro is given is where it was written)
    println!("{:?}", given!((line!(), column!())));
    let (above, below) = (line!(),
                          line!());
    println!("{} {}", above, below);
    println!("{}", file!().ends_with("place_macros.rs"));
    println!("{}", module_path!());
    println!("{}", chart_room::whereabouts());
    println!("{}", chart_room::drawer::whereabouts());
    println!("{}", chart_room::drawer::label());
    let line: u32 = line!();
    let column: u32 = column!();
    println!("{}", line + 2 == line!() && column == 23);
    // (and they are literals, to a macro that takes those)
    println!("{}", concat!("line ", line!(), ", column ", column!(), " of the log"));
}
