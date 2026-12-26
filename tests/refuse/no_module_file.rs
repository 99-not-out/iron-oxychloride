// A module that is said to be in a file of its own, where there is no such file.

mod ropewalk;

mod loft {
    #[allow(dead_code)] pub mod sails;

    pub fn bolts() -> u8 {
        12
    }
}

fn main() {
    // (and one inside a function has no file that it could be in)
    mod locker;
    println!("{}", loft::bolts());
}
