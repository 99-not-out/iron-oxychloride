// std::hint: what is said to the compiler, and changes no answer.

#[lisp = "black-box"]
pub fn black_box<T>(value: T) -> T;
pub fn spin_loop();

// (what must not be is looked for all the same, and is a panic)
pub unsafe fn unreachable_unchecked() -> ! {
    panic!("`unreachable_unchecked` was come to")
}
pub unsafe fn assert_unchecked(holds: bool) {
    if !holds {
        panic!("what `assert_unchecked` was told does not hold")
    }
}

pub fn cold_path() {}
pub fn select_unpredictable<T>(holds: bool, one: T, other: T) -> T {
    if holds { one } else { other }
}
