// Who owns what a raw pointer is to: a Box and an Rc given up for a pointer
// and made again of it, a value that is kept from being dropped, a place that
// has no value yet, and lists whose links are pointers.

use std::marker::PhantomData;
use std::mem::{self, ManuallyDrop, MaybeUninit};
use std::ptr::{self, NonNull};
use std::rc::Rc;

/// Says when it goes.
#[derive(Debug)]
struct Bell(&'static str);

impl Drop for Bell {
    fn drop(&mut self) {
        println!("  {} is gone", self.0);
    }
}

/// A queue: what is pushed at the back is linked from what was last there.
struct Queue<T> {
    front: Option<Box<Link<T>>>,
    back: *mut Link<T>,
}

struct Link<T> {
    value: T,
    next: Option<Box<Link<T>>>,
}

impl<T> Queue<T> {
    fn new() -> Self {
        Queue {
            front: None,
            back: ptr::null_mut(),
        }
    }

    fn push(&mut self, value: T) {
        let mut link = Box::new(Link { value, next: None });
        let at: *mut Link<T> = &mut *link;
        if self.back.is_null() {
            self.front = Some(link);
        } else {
            unsafe { (*self.back).next = Some(link) };
        }
        self.back = at;
    }

    fn pop(&mut self) -> Option<T> {
        self.front.take().map(|link| {
            let link = *link;
            self.front = link.next;
            if self.front.is_none() {
                self.back = ptr::null_mut();
            }
            link.value
        })
    }
}

/// A list that is gone along either way, and owns its links by pointers only.
struct Chain<T> {
    ends: Option<(NonNull<Ring<T>>, NonNull<Ring<T>>)>,
    len: usize,
    owns: PhantomData<Box<Ring<T>>>,
}

struct Ring<T> {
    value: T,
    before: Option<NonNull<Ring<T>>>,
    after: Option<NonNull<Ring<T>>>,
}

impl<T> Chain<T> {
    fn new() -> Self {
        Chain {
            ends: None,
            len: 0,
            owns: PhantomData,
        }
    }

    fn push_back(&mut self, value: T) {
        let ring = Box::new(Ring {
            value,
            before: None,
            after: None,
        });
        let ring = unsafe { NonNull::new_unchecked(Box::into_raw(ring)) };
        self.ends = match self.ends {
            None => Some((ring, ring)),
            Some((first, last)) => unsafe {
                (*last.as_ptr()).after = Some(ring);
                (*ring.as_ptr()).before = Some(last);
                Some((first, ring))
            },
        };
        self.len += 1;
    }

    fn pop_front(&mut self) -> Option<T> {
        let (first, last) = self.ends?;
        let ring = unsafe { Box::from_raw(first.as_ptr()) };
        self.ends = ring.after.map(|next| {
            unsafe { (*next.as_ptr()).before = None };
            (next, last)
        });
        self.len -= 1;
        Some(ring.value)
    }

    fn backwards(&self) -> Vec<&T> {
        let mut found = Vec::with_capacity(self.len);
        let mut at = self.ends.map(|(_, last)| last);
        while let Some(ring) = at {
            let ring = unsafe { ring.as_ref() };
            found.push(&ring.value);
            at = ring.before;
        }
        found
    }
}

impl<T> Drop for Chain<T> {
    fn drop(&mut self) {
        while self.pop_front().is_some() {}
    }
}

/// Room for four and no more, with no Vec behind it.
struct Four<T> {
    places: [MaybeUninit<T>; 4],
    len: usize,
}

impl<T> Four<T> {
    fn new() -> Self {
        Four {
            places: [const { MaybeUninit::uninit() }; 4],
            len: 0,
        }
    }

    fn push(&mut self, value: T) -> Result<(), T> {
        if self.len == self.places.len() {
            return Err(value);
        }
        self.places[self.len].write(value);
        self.len += 1;
        Ok(())
    }

    fn pop(&mut self) -> Option<T> {
        self.len = self.len.checked_sub(1)?;
        Some(unsafe { self.places[self.len].assume_init_read() })
    }

    fn as_slice(&self) -> &[T] {
        unsafe { std::slice::from_raw_parts(self.places.as_ptr() as *const T, self.len) }
    }
}

impl<T> Drop for Four<T> {
    fn drop(&mut self) {
        while let Some(value) = self.pop() {
            drop(value);
        }
    }
}

/// A pointer that may go to another thread: the program says so itself.
struct Lent(*mut u32);

unsafe impl Send for Lent {}

fn on_a_thread() {
    println!("to another thread");
    let mut strokes = 3;
    let lent = Lent(&mut strokes);
    std::thread::spawn(move || {
        let lent = lent;
        unsafe { *lent.0 += 1 };
    })
    .join()
    .unwrap();
    println!("{strokes}");
}

fn shown() {
    println!("a wrapper is shown as one");
    let kept = ManuallyDrop::new(Some(4));
    println!(
        "{kept:?} {:?} {}",
        *kept,
        kept == ManuallyDrop::new(Some(4))
    );
    println!("{:?}", vec![ManuallyDrop::new('k')]);
    println!("{:?}", MaybeUninit::<u8>::new(3));
    // each is Copy where what is in it is
    let pair = ManuallyDrop::new([1, 2]);
    let mut other = pair;
    other[0] = 9;
    println!("{:?} {:?}", *pair, *other);
}

fn main() {
    println!("a queue");
    let mut queue = Queue::new();
    for name in ["one", "two", "three"] {
        queue.push(name.to_string());
    }
    println!("{:?} {:?}", queue.pop(), queue.pop());
    queue.push("four".to_string());
    println!("{:?} {:?} {:?}", queue.pop(), queue.pop(), queue.pop());
    queue.push("five".to_string());
    println!("{:?} {}", queue.pop(), queue.back.is_null());

    println!("a chain");
    let mut chain = Chain::new();
    for name in ["red", "green", "blue"] {
        chain.push_back(Bell(name));
    }
    println!("{:?}", chain.backwards());
    println!("{:?}", chain.pop_front());
    println!("{} left", chain.len);
    drop(chain);

    println!("a box");
    let raw = Box::into_raw(Box::new(Bell("brass")));
    unsafe {
        (*raw).0 = "bronze";
        println!("{:?}", *raw);
        drop(Box::from_raw(raw));
    }
    let count = Box::into_raw(Box::new(41));
    unsafe {
        *count += 1;
        println!("{}", Box::from_raw(count));
    }

    println!("an Rc");
    let shared = Rc::new(Bell("tin"));
    let raw = Rc::into_raw(Rc::clone(&shared));
    println!(
        "{} {}",
        Rc::strong_count(&shared),
        raw == Rc::as_ptr(&shared)
    );
    let again = unsafe { Rc::from_raw(raw) };
    println!("{:?} {}", again, Rc::ptr_eq(&again, &shared));
    drop(again);
    println!("{}", Rc::strong_count(&shared));
    drop(shared);

    println!("kept from being dropped");
    let mut kept = ManuallyDrop::new(Bell("steel"));
    kept.0 = "iron";
    println!("{:?} {}", *kept, kept.0.len());
    let forgotten = Bell("silent");
    mem::forget(forgotten);
    unsafe { ManuallyDrop::drop(&mut kept) };
    let whole = ManuallyDrop::into_inner(ManuallyDrop::new(Bell("copper")));
    println!("{whole:?}");
    drop(whole);

    println!("no value yet");
    let mut place = MaybeUninit::<String>::uninit();
    place.write(String::from("filled"));
    println!("{}", unsafe { place.assume_init() });
    let mut number = MaybeUninit::<u8>::uninit();
    unsafe { number.as_mut_ptr().write(7) };
    println!("{}", unsafe { number.assume_init() });

    let mut four = Four::new();
    for name in ["a", "b", "c", "d", "e"] {
        if let Err(bell) = four.push(Bell(name)) {
            println!("no room for {bell:?}");
        }
    }
    println!("{:?}", four.pop().map(|bell| bell.0));
    println!("{:?}", four.as_slice());
    println!("done");
    on_a_thread();
    shown();
}
