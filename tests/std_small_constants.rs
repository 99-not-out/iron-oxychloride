// What a file is called by on this system, and the older ways to begin an
// atomic number and a `Once`.
#![allow(deprecated)]
use std::env::consts::{EXE_EXTENSION, EXE_SUFFIX};
use std::hint::{black_box, cold_path, select_unpredictable};
use std::sync::atomic::{ATOMIC_BOOL_INIT, ATOMIC_ISIZE_INIT, ATOMIC_USIZE_INIT};
use std::sync::atomic::{AtomicBool, AtomicIsize, AtomicUsize, Ordering};
use std::sync::{ONCE_INIT, Once};

static COUNT: AtomicUsize = ATOMIC_USIZE_INIT;
static DEPTH: AtomicIsize = ATOMIC_ISIZE_INIT;
static BEGUN: AtomicBool = ATOMIC_BOOL_INIT;
static ONCE: Once = ONCE_INIT;

fn begin() -> usize {
    ONCE.call_once(|| {
        BEGUN.store(true, Ordering::Relaxed);
        DEPTH.fetch_sub(2, Ordering::Relaxed);
    });
    COUNT.fetch_add(1, Ordering::SeqCst)
}

fn main() {
    println!("{} {}", begin(), begin());
    println!("{COUNT:?} {DEPTH:?} {BEGUN:?}");
    println!(
        "{EXE_SUFFIX:?} {EXE_EXTENSION:?} {:?}",
        std::env::consts::DLL_PREFIX
    );
    let library = std::env::consts::DLL_SUFFIX;
    println!(
        "{}",
        library == format!(".{}", std::env::consts::DLL_EXTENSION)
    );
    if black_box(1) > 2 {
        cold_path();
    }
    println!(
        "{}",
        select_unpredictable(COUNT.load(Ordering::Relaxed) > 1, "two", "fewer")
    );
}
