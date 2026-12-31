// `transmute` is for two types that are as large as each other.
use std::mem;

struct Pair {
    left: u32,
    right: u32,
}

unsafe fn anything<T, U>(value: T) -> U {
    unsafe { mem::transmute(value) }
}

fn main() {
    unsafe {
        let wide: u32 = mem::transmute(7u16);
        let packed = mem::transmute::<Pair, u64>(Pair { left: 1, right: 2 });
        let short = mem::transmute::<Pair, [u16; 3]>(Pair { left: 1, right: 2 });
        let thin: &u8 = mem::transmute::<&[u8], &u8>(&[1, 2]);
        println!("{wide} {packed} {short:?} {thin} {}", anything::<u8, i8>(1));
    }
}
