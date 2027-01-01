use acid::{panics, Refused};

#[derive(Clone, acid::Panics)]
struct A;

#[panics]
struct B;

fn c() -> u32 {
    acid::panic_now!()
}

#[derive(Refused)]
struct D;

#[derive(acid::Unread)]
struct F;

fn g() -> u32 {
    acid::same!(1 2)
}

mod apart {
    #[derive(acid::Nothing)]
    struct H;
}

#[derive(Unheard)]
struct I;

acid::nothing!();

fn main() {}
