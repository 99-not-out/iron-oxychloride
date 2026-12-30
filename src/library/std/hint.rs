// std::hint: what is said to the compiler, and changes no answer.

#[lisp = "black-box"]
pub fn black_box<T>(value: T) -> T;
pub fn spin_loop();

unsupported! { fn assert_unchecked, cold_path, select_unpredictable, unreachable_unchecked; }
