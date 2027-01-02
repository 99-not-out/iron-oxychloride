// Arithmetic that the caller vouches for.
fn midway(low: usize, high: usize) -> usize {
    debug_assert!(low <= high);
    // SAFETY: `low` is no more than `high`, and the half of what is between
    // them added to it is no more than `high` either
    unsafe { low.unchecked_add(high.unchecked_sub(low) / 2) }
}

fn main() {
    println!("{} {}", midway(3, 11), midway(usize::MAX - 2, usize::MAX));
    // SAFETY: each of these fits
    unsafe {
        println!("{} {}", 7_i16.unchecked_mul(-3), i64::unchecked_add(-4, 9));
        println!("{} {}", 1_u32.unchecked_shl(4), (-16_i32).unchecked_shr(2));
        println!("{}", 5_i8.unchecked_neg());
    }
}
