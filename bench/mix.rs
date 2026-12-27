// A 64-bit number stirred over and over: arithmetic that wraps, shifts and
// rotations, all of it in u64.

const ROUNDS: u64 = 50_000_000;

fn stir(seed: u64) -> u64 {
    let mut x = seed;
    x ^= x >> 29;
    x = x.wrapping_mul(0xA3B1_95C7_D2E4_F683);
    x ^= x >> 32;
    x = x.wrapping_add(0x1F3D_5B79_9A7C_E135).rotate_left(17);
    x ^ (x >> 23)
}

fn main() {
    let mut state: u64 = 0x0DDB_A11A_D0BE_5EED;
    let mut low_bits: u64 = 0;
    for round in 0..ROUNDS {
        state = stir(state ^ round);
        low_bits = low_bits.wrapping_add(state & 0xFFFF);
    }
    println!("{:016x} {}", state, low_bits);
}
