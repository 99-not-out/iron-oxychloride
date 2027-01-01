// AtomicPtr: a pointer that threads share, which is how something is made by
// the first that wants it and found by all the others.

use std::ptr;
use std::sync::atomic::{AtomicPtr, AtomicUsize, Ordering};

static MADE: AtomicUsize = AtomicUsize::new(0);
static LATEST: AtomicPtr<String> = AtomicPtr::new(ptr::null_mut());

/// What is made when it is first asked for.
struct Late<T, F> {
    place: AtomicPtr<T>,
    make: F,
}

impl<T, F> Late<T, F> {
    const fn new(make: F) -> Late<T, F> {
        Late {
            place: AtomicPtr::new(ptr::null_mut()),
            make,
        }
    }
}

impl<T, F: Fn() -> T> Late<T, F> {
    fn get(&self) -> &T {
        let there = self.place.load(Ordering::Acquire);
        if !there.is_null() {
            return unsafe { &*there };
        }
        let mine = Box::into_raw(Box::new((self.make)()));
        match self.place.compare_exchange(
            ptr::null_mut(),
            mine,
            Ordering::AcqRel,
            Ordering::Acquire,
        ) {
            Ok(_) => unsafe { &*mine },
            Err(theirs) => {
                drop(unsafe { Box::from_raw(mine) });
                unsafe { &*theirs }
            }
        }
    }
}

impl<T, F> Drop for Late<T, F> {
    fn drop(&mut self) {
        let there = *self.place.get_mut();
        if !there.is_null() {
            drop(unsafe { Box::from_raw(there) });
            println!("put away");
        }
    }
}

fn main() {
    {
        let chart = Late::new(|| {
            MADE.fetch_add(1, Ordering::Relaxed);
            vec!["reef", "shoal"]
        });
        println!("{:?} {}", chart.get(), chart.get().len());
        std::thread::scope(|s| {
            for _ in 0..4 {
                s.spawn(|| assert_eq!(chart.get()[1], "shoal"));
            }
        });
        println!("made {}", MADE.load(Ordering::Relaxed));
        let _never_asked: Late<i32, _> = Late::new(|| 5);
    }

    let (mut port, mut starboard) = (1, 2);
    let (left, right): (*mut i32, *mut i32) = (&mut port, &mut starboard);
    let side = AtomicPtr::from(left);
    println!("{}", side.load(Ordering::SeqCst) == left);
    // it is not what was expected, and stays
    println!(
        "{}",
        side.compare_exchange(right, right, Ordering::SeqCst, Ordering::SeqCst) == Err(left)
    );
    println!("{}", side.swap(right, Ordering::SeqCst) == left);
    unsafe { *side.load(Ordering::SeqCst) += 10 };
    let changed = side.fetch_update(Ordering::SeqCst, Ordering::SeqCst, |p| {
        if p == right {
            Some(left)
        } else {
            None
        }
    });
    println!("{}", changed == Ok(right));
    unsafe { *side.into_inner() += 20 };
    println!("{port} {starboard}");

    println!("{}", LATEST.load(Ordering::Relaxed).is_null());
    let name = Box::into_raw(Box::new(String::from("tern")));
    LATEST.store(name, Ordering::Release);
    println!("{}", unsafe { &*LATEST.load(Ordering::Acquire) });
    drop(unsafe { Box::from_raw(LATEST.swap(ptr::null_mut(), Ordering::AcqRel)) });
    println!(
        "{:?} {}",
        AtomicPtr::<u8>::default(),
        std::mem::size_of::<AtomicPtr<[u64; 4]>>()
    );
    let (mut wing, pinned) = (7u16, Box::pin(String::from("fixed")));
    let held = AtomicPtr::new(&mut wing);
    println!(
        "{}",
        format!("{:p}", held) == format!("{:p}", held.load(Ordering::SeqCst))
    );
    println!(
        "{:p} {}",
        AtomicPtr::<u8>::default(),
        std::any::type_name_of_val(&held)
    );
    println!("{}", format!("{:p}", pinned) == format!("{:p}", &*pinned));
}
