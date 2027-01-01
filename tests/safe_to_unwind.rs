// The names that say what may be seen after a panic: `UnwindSafe` and
// `RefUnwindSafe`, as bounds, beside the trait of a `dyn`, and with an `impl`.
// `Unpin`, which nothing asks either, may be given to a type in the same way.
use std::panic::{self, catch_unwind, AssertUnwindSafe, RefUnwindSafe, UnwindSafe};

struct Winch {
    turns: u8,
}

impl UnwindSafe for Winch {}
impl RefUnwindSafe for Winch {}

struct Crate<T>(T);

impl<T: UnwindSafe> UnwindSafe for Crate<T> {}
impl<T> Unpin for Crate<T> {}

trait Job: UnwindSafe {
    fn run(&self) -> u8;
}

impl Job for Winch {
    fn run(&self) -> u8 {
        if self.turns > 9 {
            panic!("the cable parted");
        }
        self.turns * 2
    }
}

fn kept<T: UnwindSafe + RefUnwindSafe>(held: T) -> T {
    held
}

fn tried<F>(work: F) -> Option<u8>
where
    F: FnOnce() -> u8 + panic::UnwindSafe,
{
    catch_unwind(work).ok()
}

// Names of the program's own are its own.
mod own {
    pub trait UnwindSafe {
        fn safe(&self) -> bool {
            true
        }
    }
    impl UnwindSafe for u8 {}
}

fn main() {
    panic::set_hook(Box::new(|_| ()));
    println!("{}", kept(Winch { turns: 3 }).run());
    let jobs: Vec<Box<dyn Job + Send + UnwindSafe>> =
        vec![Box::new(Winch { turns: 4 }), Box::new(Winch { turns: 10 })];
    for job in jobs {
        println!("{:?}", tried(move || job.run()));
    }
    let steady: Box<dyn Fn() -> u8 + UnwindSafe + RefUnwindSafe> = Box::new(|| 2);
    println!("{}", steady());
    let lent: &(dyn Fn() -> u8 + RefUnwindSafe) = &|| 8;
    println!("{}", lent());
    let mut count = 0;
    let caught = catch_unwind(AssertUnwindSafe(|| {
        count += 1;
        count
    }));
    println!("{:?} {count}", caught.ok());
    println!("{}", Crate(5).0);
    println!("{}", own::UnwindSafe::safe(&5u8));
}
